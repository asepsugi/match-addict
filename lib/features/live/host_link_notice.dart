import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'host_link_notice_stub.dart' if (dart.library.js_interop) 'host_link_notice_web.dart';

export 'host_link_notice_stub.dart' if (dart.library.js_interop) 'host_link_notice_web.dart';

/// Toast 24bf ("Ada turnamen berjalan · Serah terima host tertunda") di Beranda browser ini. `main()` mengisinya dari
/// [takeHostLinkNotice] sekali saat boot; test dan app native tetap false.
final hostLinkNoticeProvider = Provider<bool>((ref) => false);
