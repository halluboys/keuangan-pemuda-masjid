import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/database/app_database.dart';
import '../core/keuangan/hitung.dart';
import '../core/theme/warna_keuangan.dart';
import '../core/utils/currency.dart';
import '../core/utils/date.dart';
import '../core/utils/whole_amount_input_formatter.dart';

Future<T?> bukaHalaman<T>(BuildContext context, Widget halaman) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => halaman));

class LencanaKehadiran extends StatelessWidget {
  const LencanaKehadiran(
    this.status, {
    super.key,
    this.dipilih,
    this.onSelected,
  });
  final Kehadiran status;
  final bool? dipilih;
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) {
    final gelap = Theme.of(context).brightness == Brightness.dark;
    final (latar, teks, ikon) = switch (status) {
      Kehadiran.hadir => (
        gelap ? const Color(0xFF234337) : const Color(0xFFD7F1E2),
        gelap ? const Color(0xFFA6EAC0) : const Color(0xFF135A34),
        Icons.check_circle_rounded,
      ),
      Kehadiran.tidakHadir => (
        gelap ? const Color(0xFF552E38) : const Color(0xFFFCE0E3),
        gelap ? const Color(0xFFFFBBC4) : const Color(0xFF91283C),
        Icons.cancel_rounded,
      ),
      Kehadiran.izin => (
        gelap ? const Color(0xFF583523) : const Color(0xFFFFE2D3),
        gelap ? const Color(0xFFFFCAA9) : const Color(0xFF873810),
        Icons.warning_rounded,
      ),
      Kehadiran.sakit => (
        gelap ? const Color(0xFF503D22) : const Color(0xFFFFEDCC),
        gelap ? const Color(0xFFFFD899) : const Color(0xFF764800),
        Icons.info_rounded,
      ),
    };
    final label = Text(labelKehadiran[status]!, style: TextStyle(color: teks));
    if (dipilih case final bool aktif) {
      return ChoiceChip(
        selected: aktif,
        label: label,
        avatar: Icon(ikon, size: 16, color: teks),
        showCheckmark: false,
        selectedColor: latar,
        side: BorderSide(
          color: aktif ? teks : Theme.of(context).colorScheme.outlineVariant,
        ),
        onSelected: onSelected,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: latar,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ikon, size: 15, color: teks),
            const SizedBox(width: 4),
            label,
          ],
        ),
      ),
    );
  }
}

String tanggalTeks(String iso) {
  final tanggal = DateTime.tryParse(iso);
  return tanggal == null ? '—' : formatTanggal(tanggal);
}

String waktuTeks(String iso) {
  final waktu = DateTime.tryParse(iso)?.toLocal();
  return waktu == null ? '—' : '${formatTanggal(waktu)} · ${formatJam(waktu)}';
}

String pesanError(Object e) => switch (e) {
  StateError() => e.message,
  FormatException() => e.message,
  _ => 'Tindakan gagal. Periksa data atau coba lagi.',
};

void kabar(BuildContext context, String pesan) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(pesan)));
}

Future<bool> konfirmasi(
  BuildContext context,
  String judul,
  String pesan, {
  String tombol = 'Lanjutkan',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(judul),
        content: Text(pesan),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tombol),
          ),
        ],
      ),
    ) ??
    false;

class DataView<T> extends StatefulWidget {
  const DataView({
    super.key,
    required this.store,
    required this.muat,
    required this.builder,
  });
  final AppDatabase store;
  final Future<T> Function() muat;
  final Widget Function(BuildContext, T) builder;

  @override
  State<DataView<T>> createState() => _DataViewState<T>();
}

class _DataViewState<T> extends State<DataView<T>> {
  late Future<T> _data;
  @override
  void initState() {
    super.initState();
    _data = widget.muat();
    widget.store.addListener(_segarkan);
  }

  @override
  void didUpdateWidget(covariant DataView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_segarkan);
      widget.store.addListener(_segarkan);
    }
    _data = widget.muat();
  }

  void _segarkan() {
    if (!mounted) return;
    final data = widget.muat();
    setState(() {
      _data = data;
    });
  }

  @override
  void dispose() {
    widget.store.removeListener(_segarkan);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(pesanError(snapshot.error!)),
              ),
              OutlinedButton(
                onPressed: _segarkan,
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      return widget.builder(context, snapshot.requireData);
    },
  );
}

class HalamanForm extends StatefulWidget {
  const HalamanForm({
    super.key,
    required this.judul,
    required this.isi,
    required this.simpan,
    this.label = 'Simpan',
    this.aksiKedua,
    this.labelKedua,
    this.bolehSimpan,
    this.aksiTetap = false,
  });
  final String judul;
  final WidgetBuilder isi;
  final Future<bool> Function(BuildContext) simpan;
  final Future<bool> Function(BuildContext)? aksiKedua;
  final String label;
  final String? labelKedua;
  final bool Function()? bolehSimpan;
  final bool aksiTetap;

  @override
  State<HalamanForm> createState() => _HalamanFormState();
}

class _HalamanFormState extends State<HalamanForm> {
  final _form = GlobalKey<FormState>();
  bool _sibuk = false;

  Future<void> _jalan(Future<bool> Function(BuildContext) aksi) async {
    if (_sibuk) return;
    FocusScope.of(context).unfocus();
    final tidakValid = _form.currentState!.validateGranularly();
    if (tidakValid.isNotEmpty) {
      final pertama = tidakValid.first;
      kabar(context, pertama.errorText ?? 'Periksa isian yang ditandai.');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (pertama.mounted) {
          Scrollable.ensureVisible(
            pertama.context,
            alignment: 0.15,
            duration: const Duration(milliseconds: 250),
          );
        }
      });
      return;
    }
    setState(() => _sibuk = true);
    try {
      if (await aksi(context) && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) kabar(context, pesanError(e));
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final aktif = !_sibuk && (widget.bolehSimpan?.call() ?? true);
    final tindakan = [
      FilledButton(
        onPressed: aktif ? () => _jalan(widget.simpan) : null,
        child: Text(_sibuk ? 'Memproses…' : widget.label),
      ),
      if (widget.aksiKedua case final aksi?)
        OutlinedButton(
          onPressed: aktif ? () => _jalan(aksi) : null,
          child: Text(widget.labelKedua!),
        ),
    ];
    return PopScope(
      canPop: !_sibuk,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.judul)),
        body: Form(
          key: _form,
          onChanged: () => setState(() {}),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AbsorbPointer(absorbing: _sibuk, child: widget.isi(context)),
              if (!widget.aksiTetap) ...[
                const SizedBox(height: 16),
                ...tindakan,
              ],
            ],
          ),
        ),
        bottomNavigationBar: widget.aksiTetap
            ? SafeArea(
                minimum: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: tindakan,
                ),
              )
            : null,
      ),
    );
  }
}

Widget ruang(Widget child) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: child);

enum WarnaKartu {
  kas(Icons.account_balance_wallet_rounded, Color(WarnaKeuangan.kas)),
  pemasukan(Icons.south_west_rounded, Color(WarnaKeuangan.pemasukan)),
  pengeluaran(Icons.north_east_rounded, Color(WarnaKeuangan.pengeluaran)),
  upah(Icons.request_quote_rounded, Color(WarnaKeuangan.upah)),
  denda(Icons.pending_actions_rounded, Color(WarnaKeuangan.denda)),
  piutang(Icons.receipt_long_rounded, Color(WarnaKeuangan.piutang)),
  pinjaman(Icons.handshake_outlined, Color(WarnaKeuangan.pinjaman)),
  anggota(Icons.groups_rounded, Color(0xFF515B69));

  const WarnaKartu(this.ikon, this.warna);
  final IconData ikon;
  final Color warna;
}

WarnaKartu warnaArus(String tabel) => switch (tabel) {
  'pengeluaran' => WarnaKartu.pengeluaran,
  'pekerjaan' || 'penerimaan_upah' => WarnaKartu.upah,
  'denda' || 'pembayaran_denda' => WarnaKartu.denda,
  'pemasukan_lain' => WarnaKartu.pemasukan,
  'pinjaman' => WarnaKartu.pinjaman,
  'pengembalian_pinjaman' => WarnaKartu.pemasukan,
  _ => WarnaKartu.kas,
};

WarnaKartu warnaPiutang(String jenis) => switch (jenis) {
  'upah' => WarnaKartu.upah,
  'denda' => WarnaKartu.denda,
  _ => WarnaKartu.pinjaman,
};

TextStyle gayaNominal(
  BuildContext context, {
  bool utama = false,
  TextStyle? dasar,
}) {
  final teks = Theme.of(context).textTheme;
  return (dasar ?? (utama ? teks.headlineSmall! : teks.bodyMedium!)).copyWith(
    fontWeight: utama ? FontWeight.w700 : FontWeight.w600,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

class TeksNominal extends StatelessWidget {
  const TeksNominal(
    this.nilai, {
    super.key,
    this.utama = false,
    this.semanticsLabel,
  });

  final String nilai;
  final bool utama;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Text(
    nilai,
    semanticsLabel: semanticsLabel,
    textAlign: utama ? TextAlign.start : TextAlign.end,
    style: gayaNominal(context, utama: utama),
  );
}

Color latarRingkasan(BuildContext context, WarnaKartu aksen) {
  final tema = Theme.of(context);
  return Color.alphaBlend(
    aksen.warna.withValues(
      alpha: tema.brightness == Brightness.dark ? 0.23 : 0.08,
    ),
    tema.cardTheme.color ?? tema.colorScheme.surface,
  );
}

Widget nilaiDenganPanah(String nilai) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Flexible(child: TeksNominal(nilai)),
    const SizedBox(width: 4),
    const Icon(Icons.chevron_right_rounded, size: 19),
  ],
);

const ruangTombolTambah = SizedBox(height: 80);

class KartuBaris extends StatelessWidget {
  const KartuBaris({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.isThreeLine = false,
    this.ringkasan = false,
    this.aksen,
    this.ikon,
  });

  final Widget title;
  final Widget? subtitle, leading, trailing;
  final VoidCallback? onTap;
  final bool enabled, isThreeLine, ringkasan;
  final WarnaKartu? aksen;
  final IconData? ikon;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final warna = aksen?.warna;
    final akhir =
        trailing ??
        (onTap != null
            ? const Icon(Icons.chevron_right_rounded, size: 19)
            : null);
    return Card(
      color: ringkasan && aksen != null
          ? latarRingkasan(context, aksen!)
          : null,
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, batas) {
          final susun =
              trailing != null &&
              batas.maxWidth < 400 &&
              MediaQuery.textScalerOf(context).scale(16) > 19;
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 4,
            ),
            horizontalTitleGap: 10,
            title: title,
            titleTextStyle: tema.textTheme.titleMedium,
            subtitle: susun
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (subtitle != null) subtitle!,
                      const SizedBox(height: 6),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: trailing!,
                      ),
                    ],
                  )
                : subtitle,
            leading:
                leading ??
                (warna == null
                    ? null
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: warna,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(
                            ikon ?? aksen!.ikon,
                            size: 20,
                            color: Colors.white,
                          ),
                        ),
                      )),
            trailing: susun ? null : akhir,
            enabled: enabled,
            isThreeLine: isThreeLine && !susun,
            onTap: onTap,
          );
        },
      ),
    );
  }
}

class BagianForm extends StatelessWidget {
  const BagianForm(this.judul, this.isi, {super.key, this.petunjuk});

  final String judul;
  final String? petunjuk;
  final List<Widget> isi;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(judul, style: tema.textTheme.titleMedium),
            if (petunjuk != null) ...[
              const SizedBox(height: 4),
              Text(petunjuk!, style: tema.textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            ...isi,
          ],
        ),
      ),
    );
  }
}

class KeteranganBaris extends StatelessWidget {
  const KeteranganBaris(this.baris, {super.key});
  final List<String> baris;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final isi in baris)
        if (isi.isNotEmpty) Text(isi),
    ],
  );
}

class TandaStatus extends StatelessWidget {
  const TandaStatus(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tema.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: tema.textTheme.labelSmall?.copyWith(
            color: tema.colorScheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

final _hurufAwal = RegExp(r'\p{L}', unicode: true);

final _kapitalHurufAwal = TextInputFormatter.withFunction((_, baru) {
  if (!baru.composing.isCollapsed) return baru;
  final cocok = _hurufAwal.firstMatch(baru.text);
  if (cocok == null) return baru;
  return baru.replaced(
    TextRange(start: cocok.start, end: cocok.end),
    cocok[0]!.toUpperCase(),
  );
});

Widget kolom(
  String label,
  String awal,
  ValueChanged<String> berubah, {
  bool wajib = false,
  bool nominal = false,
  int baris = 1,
  String? hint,
  Key? key,
  List<TextInputFormatter>? formatter,
  TextInputType? tipe,
  bool kapital = true,
}) => ruang(
  TextFormField(
    key: key,
    initialValue: awal,
    onChanged: berubah,
    keyboardType: tipe ?? (nominal ? TextInputType.number : null),
    textCapitalization: !kapital || nominal || tipe != null
        ? TextCapitalization.none
        : baris > 1
        ? TextCapitalization.sentences
        : TextCapitalization.words,
    maxLines: baris,
    inputFormatters:
        formatter ??
        (nominal
            ? const [WholeAmountInputFormatter()]
            : kapital && tipe == null
            ? [_kapitalHurufAwal]
            : null),
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      prefixText: nominal ? 'Rp ' : null,
    ),
    validator: (s) {
      if (wajib && (s == null || s.trim().isEmpty)) {
        return '$label wajib diisi.';
      }
      if (nominal && (parseWholeAmountInput(s ?? '') ?? 0) <= 0) {
        return '$label harus lebih dari nol.';
      }
      return null;
    },
  ),
);

Widget pilih<T>(
  String label,
  T? nilai,
  Map<T, String> opsi,
  ValueChanged<T?> berubah, {
  Map<T, String> rincian = const {},
}) => ruang(
  DropdownButtonFormField<T>(
    key: ValueKey((label, nilai)),
    initialValue: opsi.containsKey(nilai) ? nilai : null,
    isExpanded: true,
    itemHeight: rincian.isEmpty ? kMinInteractiveDimension : null,
    selectedItemBuilder: (_) => [
      for (final nama in opsi.values)
        Text(nama, maxLines: 1, overflow: TextOverflow.ellipsis),
    ],
    decoration: InputDecoration(labelText: label),
    items: opsi.entries
        .map(
          (e) => DropdownMenuItem(
            value: e.key,
            child: rincian.containsKey(e.key)
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.value, overflow: TextOverflow.ellipsis),
                        Text(
                          rincian[e.key]!,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  )
                : Text(e.value, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(),
    onChanged: berubah,
  ),
);

Widget pilihTanggal(
  BuildContext context,
  String label,
  String nilai,
  ValueChanged<String> ubah, {
  String? min,
  String? max,
}) => ruang(
  OutlinedButton.icon(
    icon: const Icon(Icons.calendar_today_rounded),
    label: Text('$label: ${tanggalTeks(nilai)}'),
    onPressed: () async {
      final awal = DateTime.tryParse(min ?? '') ?? DateTime(1900);
      final akhir =
          DateTime.tryParse(max ?? '') ?? DateUtils.dateOnly(DateTime.now());
      if (awal.isAfter(akhir)) return;
      final t = DateTime.tryParse(nilai) ?? akhir;
      final hasil = await showDatePicker(
        context: context,
        initialDate: t.isBefore(awal) ? awal : (t.isAfter(akhir) ? akhir : t),
        firstDate: awal,
        lastDate: akhir,
      );
      if (hasil != null) ubah(tanggalIso(hasil));
    },
  ),
);

Future<bool> cekNominal(
  BuildContext context,
  int nominal, [
  List<String> peringatan = const [],
]) async {
  final pesan = [
    if (nominal > 100000000)
      'Nominal ${formatRupiah(nominal)} melebihi Rp100.000.000.',
    ...peringatan,
  ];
  if (pesan.isEmpty) return true;
  return konfirmasi(
    context,
    'Periksa nominal',
    pesan.join('\n\n'),
    tombol: 'Tetap simpan',
  );
}

Future<void> batalkan(
  BuildContext context,
  AppDatabase store,
  String tabel,
  int id,
) async {
  String alasan = '';
  await bukaHalaman<bool>(
    context,
    HalamanForm(
      judul: 'Batalkan transaksi',
      label: 'Batalkan dengan alasan',
      isi: (_) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Transaksi tetap tercatat dalam riwayat, tetapi tidak dihitung lagi.',
          ),
          const SizedBox(height: 12),
          kolom(
            'Alasan pembatalan',
            '',
            (v) => alasan = v,
            wajib: true,
            baris: 2,
          ),
        ],
      ),
      simpan: (_) async {
        await store.batalkan(tabel, id, alasan);
        return true;
      },
    ),
  );
}

Widget daftarKosong(String pesan) => Builder(
  builder: (context) {
    final tema = Theme.of(context);
    final warna = tema.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: warna.primaryContainer,
              foregroundColor: warna.onPrimaryContainer,
              child: const Icon(Icons.inbox_outlined, size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              pesan,
              textAlign: TextAlign.center,
              style: tema.textTheme.bodyMedium?.copyWith(
                color: warna.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  },
);
