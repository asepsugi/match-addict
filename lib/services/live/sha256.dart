import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

/// SHA-256 hex huruf kecil dari teks UTF-8 (hash token host `tokenHash`/`hostKey`, `T:PIN`). Satu tempat.
String sha256Hex(String input) => crypto.sha256.convert(utf8.encode(input)).toString();
