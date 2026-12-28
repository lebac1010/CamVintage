import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/ui/arrivals.dart';
import 'package:hien/ui/theme.dart';

void main() {
  late BuildContext room;
  Future<void> enter(WidgetTester t) async {
    await t.pumpWidget(const MaterialApp(home: Text('root')));
    Navigator.push(t.element(find.text('root')), Lift(Builder(builder: (c) {
      room = c;
      return const Text('room');
    }))).ignore();
    await t.pumpAndSettle();
  }

  testWidgets('work that ends while the room is closing leaves the root alone', (t) async {
    await enter(t);
    Navigator.of(room).pop();
    await t.pump(const Duration(milliseconds: 60));
    expect(room.mounted, isTrue, reason: 'the room is still sliding away');
    closeRoom(room);
    await t.pumpAndSettle();
    expect(find.text('root'), findsOneWidget);
  });

  testWidgets('it closes its own room, not the sheet above it, and hands back results', (t) async {
    await enter(t);
    unawaited(sheet<void>(room, (_) => const Text('sheet')));
    await t.pumpAndSettle();
    closeRoom(room);
    await t.pumpAndSettle();
    expect(find.text('sheet'), findsOneWidget);
    expect(find.text('room', skipOffstage: false), findsNothing);

    await enter(t);
    final answer = sure(room, 'Hỏi', 'Nội dung', 'Có');
    await t.pumpAndSettle();
    await t.tap(find.text('Có'));
    await t.pumpAndSettle();
    expect(await answer, isTrue);
    expect(find.text('room'), findsOneWidget);
  });

  testWidgets('a shortcut closes open rooms first, and a room with unsaved work decides', (t) async {
    await t.pumpWidget(const MaterialApp(home: Text('root')));
    final hub = t.element(find.text('root')), tabs = <int>[];
    void guarded() => Navigator.push(
        hub,
        Lift(Builder(
            builder: (c) => PopScope(
                canPop: false,
                onPopInvokedWithResult: (did, _) async {
                  if (!did && await sure(c, 'Bỏ thay đổi?', '', 'Bỏ') && c.mounted) closeRoom(c);
                },
                child: const Text('room'))))).ignore();
    Future<void> feed() => Arrivals.open(hub, {'what': 'post'}, tab: tabs.add, import: () {});
    Future<void> wait([int n = 45]) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    guarded();
    Navigator.push(hub, Lift(const Text('plain'))).ignore();
    await t.pumpAndSettle();
    feed().ignore();
    await wait();
    expect(find.text('plain'), findsNothing);
    expect(find.text('Bỏ thay đổi?'), findsOneWidget, reason: 'it waits however long the question is open');
    Navigator.pop(t.element(find.text('Bỏ thay đổi?')), false);
    await wait();
    expect(find.text('room'), findsOneWidget);
    expect(tabs, isEmpty);

    feed().ignore();
    await wait(6);
    await t.tap(find.text('Bỏ'));
    await wait();
    expect(find.text('root'), findsOneWidget);
    expect(tabs, [2]);
  });

  testWidgets('system bars keep their ink readable in dark and light rooms', (t) async {
    await t.pumpWidget(MaterialApp(theme: hienTheme(dark: false), home: const Text('root')));
    final hub = t.element(find.text('root'));
    Navigator.push(hub, Lift(const Scaffold(body: Text('light')))).ignore();
    await t.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    Navigator.push(hub, Lift(booth(const Scaffold(body: Text('booth'))))).ignore();
    await t.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
    expect(SystemChrome.latestStyle?.systemNavigationBarIconBrightness, Brightness.light);
  });
}
