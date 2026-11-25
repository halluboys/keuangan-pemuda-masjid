import 'package:intl/intl.dart';

String formatTanggal(DateTime date) =>
    DateFormat('d MMMM yyyy', 'id_ID').format(date);
String formatTanggalPendek(DateTime date) =>
    DateFormat('d MMM yyyy', 'id_ID').format(date);
String formatTanggalHari(DateTime date) =>
    DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(date);
String formatBulanTahun(int bulan, int tahun) =>
    DateFormat('MMMM yyyy', 'id_ID').format(DateTime(tahun, bulan));
String formatJam(DateTime date) => DateFormat('HH:mm', 'id_ID').format(date);

int getBulanIni() => DateTime.now().month;
int getTahunIni() => DateTime.now().year;
DateTime getHariIni() =>
    DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

int hitungHariMenuju(DateTime target) {
  final now = DateTime.now();
  return target.difference(DateTime(now.year, now.month, now.day)).inDays;
}

DateTime fromTimestamp(int ts) => DateTime.fromMillisecondsSinceEpoch(ts);
int toTimestamp(DateTime dt) => dt.millisecondsSinceEpoch;
