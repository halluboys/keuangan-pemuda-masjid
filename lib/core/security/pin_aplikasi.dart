import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum HasilBukaPin { cocok, salah, tunggu, tidakLengkap }

class PinAplikasi {
  PinAplikasi({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
    DateTime Function()? waktu,
  }) : _storage = storage,
       _waktu = waktu ?? DateTime.now;

  static const _key = 'pemudamasjid.pin';
  static const _keyPercobaan = 'pemudamasjid.pin.percobaan';
  static final _format = RegExp(r'^[0-9]{6}$');
  final FlutterSecureStorage _storage;
  final DateTime Function() _waktu;
  String? _hash;
  int _jumlahSalah = 0;
  DateTime? _tungguSampai;

  bool get aktif => _hash != null;

  int get sisaDetik {
    final sisa = _tungguSampai?.difference(_waktu()).inMilliseconds ?? 0;
    return sisa <= 0 ? 0 : (sisa + 999) ~/ 1000;
  }

  static bool valid(String pin) => _format.hasMatch(pin);

  Future<void> muat() async {
    _hash = await _storage.read(key: _key);
    final tersimpan = aktif ? await _storage.read(key: _keyPercobaan) : null;
    final data = tersimpan == null ? null : jsonDecode(tersimpan);
    _jumlahSalah = data == null ? 0 : data['jumlah'] as int;
    final sampai = data == null ? null : data['sampai'] as int?;
    _tungguSampai = sampai == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(sampai);
  }

  Future<HasilBukaPin> cobaBuka(String pin) async {
    if (sisaDetik > 0) return HasilBukaPin.tunggu;
    if (!valid(pin)) return HasilBukaPin.tidakLengkap;
    if (await cocok(pin)) {
      await _resetPercobaan();
      return HasilBukaPin.cocok;
    }
    _jumlahSalah++;
    if (_jumlahSalah >= 5) {
      _tungguSampai = _waktu().add(Duration(seconds: 30 * (_jumlahSalah - 4)));
    }
    await _storage.write(
      key: _keyPercobaan,
      value: jsonEncode({
        'jumlah': _jumlahSalah,
        'sampai': _tungguSampai?.millisecondsSinceEpoch,
      }),
    );
    return sisaDetik > 0 ? HasilBukaPin.tunggu : HasilBukaPin.salah;
  }

  Future<void> _resetPercobaan() async {
    if (_jumlahSalah == 0) return;
    await _storage.delete(key: _keyPercobaan);
    _jumlahSalah = 0;
    _tungguSampai = null;
  }

  Future<void> simpan(String pin) async {
    if (!valid(pin)) throw const FormatException('PIN harus 6 angka.');
    final acak = Random.secure();
    final salt = List<int>.generate(16, (_) => acak.nextInt(256));
    final digest = await compute(_turunkanHash, (pin, salt));
    final hash = '${base64UrlEncode(salt)}:${base64UrlEncode(digest)}';
    await _storage.write(key: _key, value: hash);
    _hash = hash;
  }

  Future<void> hapus() async {
    await _storage.delete(key: _key);
    _hash = null;
  }

  Future<bool> cocok(String pin) async {
    final bagian = _hash?.split(':');
    if (!valid(pin) || bagian == null || bagian.length != 2) return false;
    try {
      final salt = base64Url.decode(bagian.first);
      final tersimpan = base64Url.decode(bagian.last);
      if (salt.length != 16 || tersimpan.length != 32) return false;
      final digest = await compute(_turunkanHash, (pin, salt));
      var beda = 0;
      for (var i = 0; i < digest.length; i++) {
        beda |= digest[i] ^ tersimpan[i];
      }
      return beda == 0;
    } on FormatException {
      return false;
    }
  }

  static List<int> _turunkanHash((String, List<int>) data) {
    final (pin, salt) = data;
    final hmac = Hmac(sha256, utf8.encode(pin));
    var blok = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final hasil = List<int>.of(blok);
    for (var i = 1; i < 100000; i++) {
      blok = hmac.convert(blok).bytes;
      for (var j = 0; j < hasil.length; j++) {
        hasil[j] ^= blok[j];
      }
    }
    return hasil;
  }
}
