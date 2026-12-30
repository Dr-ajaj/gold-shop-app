/// The barcode camera in the browser: its picture is a `<video>` element that
/// Flutter places in the page. Chrome pauses a video each time the element
/// leaves the page, and Flutter moves it while the sheet opens and redraws,
/// so the box stays empty (light) while the camera is on. This plays every
/// paused camera video again.
library;

import 'dart:js_interop';

import 'package:web/web.dart' as web;

void resumeCameraVideos() {
  void scan(web.NodeList vids) {
    for (var i = 0; i < vids.length; i++) {
      final n = vids.item(i);
      if (n == null || !n.isA<web.HTMLVideoElement>()) continue;
      final v = n as web.HTMLVideoElement;
      if (v.srcObject == null || !v.paused || v.ended) continue;
      v.play().toDart.then((_) {}, onError: (Object _) {});
    }
  }

  scan(web.document.querySelectorAll('video'));
  // Flutter keeps part of the page in shadow roots.
  final hosts = web.document.querySelectorAll('flutter-view, flt-glass-pane, flt-platform-view');
  for (var i = 0; i < hosts.length; i++) {
    final h = hosts.item(i);
    if (h == null || !h.isA<web.Element>()) continue;
    final s = (h as web.Element).shadowRoot;
    if (s != null) scan(s.querySelectorAll('video'));
  }
}
