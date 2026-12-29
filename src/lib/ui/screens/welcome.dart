import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import '../../domain/film.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import '../words.dart';

/// Three pages, each one a thing you can touch.
class Welcome extends StatefulWidget {
  const Welcome({super.key, required this.done});
  final VoidCallback done;
  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  final _p = PageController();
  int _i = 0;
  double _pull = .3;
  Film _film = films.first;

  @override
  void dispose() {
    _p.dispose();
    super.dispose();
  }

  void _next() {
    if (_i < 2) {
      _p.nextPage(duration: const Duration(milliseconds: 480), curve: Curves.easeOutCubic);
      return;
    }
    Feel.clunk();
    context.library.prefs
      ..welcomed = true
      ..film = _film.id;
    context.library.touch();
    widget.done();
  }

  @override
  Widget build(BuildContext context) => Theme(
      data: hienTheme(),
      child: Scaffold(
          body: Tray(
              child: SafeArea(
                  child: Column(children: [
        Expanded(
            child: PageView(controller: _p, onPageChanged: (i) => setState(() => _i = i), children: [
          _page('RetroReel', 'Một phòng tối bỏ vừa túi áo. Chạm vào khay thuốc thử xem.', Canister(films[2], yaw: -.25, pull: .8)),
          _page(
              'Chọn cuộn đầu tiên',
              '${_film.name}. ${_film.note} Vuốt ngang để đổi, kéo lên để phim ra dài hơn và màu đậm hơn.',
              FilmRack(films: films.take(20).toList(), selected: _film.id, fraction: .56, pull: _pull, onPull: (v) => setState(() => _pull = v), onSelect: (f) => setState(() => _film = f!))),
          _page('Ảnh ở lại với bạn', 'Mọi tấm nằm trong máy, không cần tài khoản, không quảng cáo. RetroReel chỉ xin quyền máy ảnh khi bạn mở máy ảnh, và quyền thư viện khi bạn nhập hoặc lưu ảnh.', Canister(_film, yaw: .2, pull: .15)),
        ])),
        Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(22, 0, 22, 22),
            child: Row(children: [
              for (var i = 0; i < 3; i++) AnimatedContainer(duration: const Duration(milliseconds: 260), margin: const EdgeInsetsDirectional.only(end: 7), width: i == _i ? 26 : 9, height: 5, color: i == _i ? C.paper : const Color(0x66F4EFE7)),
              const Spacer(),
              FilledButton(onPressed: _next, child: Text(_i == 2 ? 'Bật đèn đỏ' : 'Tiếp')),
            ])),
      ])))));

  Widget _page(String title, String body, Widget art) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: art),
        // In a low window the words scroll rather than run out of it.
        Flexible(flex: 0, child: LayoutBuilder(builder: (c, _) => ConstrainedBox(constraints: BoxConstraints(maxHeight: math.max(120, MediaQuery.sizeOf(c).height * .55)), child: SingleChildScrollView(padding: const EdgeInsetsDirectional.fromSTEB(22, 0, 40, 28), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: T.display.copyWith(fontSize: title.length < 6 ? 84 : 38, height: 1.05)), const SizedBox(height: 14), ConstrainedBox(constraints: const BoxConstraints(minHeight: 104), child: Text(body, style: T.body.copyWith(fontSize: 17)))]))))),
      ]);
}
