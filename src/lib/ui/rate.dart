import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/phone.dart';
import 'scope.dart';
import 'theme.dart';

const contact = 'cheepapps@gmail.com', privacyPage = 'https://cheepapps-software.web.app/retroreel/privacy.html';

/// Both ways out are open to everyone: stores do not allow sending only the happy ones to them.
Future<void> rateApp(BuildContext c) async {
  if (!await Phone.store(page: true) && c.mounted) say(c, 'Chưa mở được cửa hàng ứng dụng');
}

Future<void> writeOpinion(BuildContext c) async {
  final t = await askText(c, 'Điều gì chưa ổn?', max: 900, lines: 6, yes: 'Gửi');
  if (t == null || t.isEmpty || !c.mounted) return;
  if (await Phone.mail(contact, 'RetroReel ${await Phone.version() ?? ''}'.trim(), t) || !c.mounted) return;
  await SharePlus.instance.share(ShareParams(text: 'Góp ý cho RetroReel: $t', sharePositionOrigin: shareSpot(c)));
}

/// Asked once, after the fifth picture leaves the darkroom.
void countExport(BuildContext c) {
  final lib = c.library, p = lib.prefs;
  if (p.prompted < 0) return;
  p.prompted = p.prompted >= 4 ? -1 : p.prompted + 1;
  lib.save().ignore();
  // iOS shows its own small card and decides whether to. Android would throw the person into the store, so there it stays in "Tôi".
  if (p.prompted < 0 && Platform.isIOS) Future.delayed(const Duration(milliseconds: 1400), Phone.store);
}
