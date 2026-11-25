import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/security/pin_aplikasi.dart';

class PenghalangKembali extends NavigatorObserver {
  final _entri = _IzinKembali();

  bool get terbuka => _entri.canPopNotifier.value;
  set terbuka(bool nilai) => _entri.canPopNotifier.value = nilai;

  void _daftar(Route<dynamic>? route) {
    if (route is ModalRoute) route.registerPopEntry(_entri);
  }

  void _lepas(Route<dynamic>? route) {
    if (route is ModalRoute) route.unregisterPopEntry(_entri);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _daftar(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _lepas(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _lepas(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _lepas(oldRoute);
    _daftar(newRoute);
  }

  void dispose() => _entri.canPopNotifier.dispose();
}

class _IzinKembali extends PopEntry<Object?> {
  @override
  final ValueNotifier<bool> canPopNotifier = ValueNotifier(false);
}

class KunciAplikasi extends StatefulWidget {
  const KunciAplikasi({
    super.key,
    required this.pin,
    this.kembali,
    required this.child,
  });
  final PinAplikasi pin;
  final PenghalangKembali? kembali;
  final Widget child;

  @override
  State<KunciAplikasi> createState() => _KunciAplikasiState();
}

class _KunciAplikasiState extends State<KunciAplikasi>
    with WidgetsBindingObserver {
  final _isi = TextEditingController();
  bool _memuat = true;
  bool _terkunci = true;
  bool _sibuk = false;
  bool _gagal = false;
  String? _pesan;
  int _generasi = 0;
  bool _diLatar = false;
  Timer? _hitungMundur;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _muat();
  }

  Future<void> _muat() async {
    setState(() {
      _memuat = true;
      _gagal = false;
    });
    try {
      await widget.pin.muat();
      if (mounted) {
        setState(() => _terkunci = widget.pin.aktif);
        widget.kembali?.terbuka = !_terkunci;
        _pantauJeda();
      }
    } catch (_) {
      if (mounted) setState(() => _gagal = true);
    } finally {
      if (mounted) setState(() => _memuat = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _diLatar = true;
    } else if (state == AppLifecycleState.resumed && _diLatar) {
      _diLatar = false;
    } else {
      return;
    }
    if (!widget.pin.aktif) return;
    widget.kembali?.terbuka = false;
    _generasi++;
    FocusManager.instance.primaryFocus?.unfocus();
    _isi.clear();
    setState(() {
      _terkunci = true;
      _pesan = null;
    });
  }

  Future<void> _buka() async {
    if (_sibuk || widget.pin.sisaDetik > 0) return;
    final generasi = _generasi;
    setState(() => _sibuk = true);
    try {
      final hasil = await widget.pin.cobaBuka(_isi.text);
      if (mounted) _pantauJeda();
      if (!mounted || generasi != _generasi) return;
      _isi.clear();
      if (hasil == HasilBukaPin.cocok) widget.kembali?.terbuka = true;
      setState(() {
        if (hasil == HasilBukaPin.cocok) _terkunci = false;
        _pesan = switch (hasil) {
          HasilBukaPin.salah => 'PIN tidak cocok.',
          HasilBukaPin.tidakLengkap => 'Masukkan 6 angka PIN.',
          _ => null,
        };
      });
    } catch (_) {
      if (mounted) setState(() => _pesan = 'PIN belum bisa diperiksa.');
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  void _pantauJeda() {
    _hitungMundur?.cancel();
    if (widget.pin.sisaDetik == 0) return;
    _hitungMundur = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (widget.pin.sisaDetik == 0) timer.cancel();
      setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hitungMundur?.cancel();
    _isi.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tutup = _memuat || _gagal || _terkunci;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!_memuat && !_gagal)
          Offstage(
            offstage: tutup,
            child: ExcludeFocus(excluding: tutup, child: widget.child),
          ),
        if (tutup)
          HeroControllerScope.none(
            child: Navigator(
              onDidRemovePage: (_) {},
              pages: [MaterialPage<void>(child: _layarKunci(context))],
            ),
          ),
      ],
    );
  }

  Widget _layarKunci(BuildContext context) {
    final sisa = widget.pin.sisaDetik;
    final bisaMencoba = !_sibuk && sisa == 0;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: SizedBox(
              width: 320,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.lock_rounded, size: 44),
                  const SizedBox(height: 16),
                  Text(
                    'Buka Pemuda Masjid',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  if (_memuat)
                    const LinearProgressIndicator()
                  else if (_gagal) ...[
                    const Text('PIN belum bisa diperiksa.'),
                    FilledButton(
                      onPressed: _muat,
                      child: const Text('Coba lagi'),
                    ),
                  ] else ...[
                    KolomPin(
                      controller: _isi,
                      label: 'PIN 6 angka',
                      pesan: sisa > 0 ? 'Coba lagi dalam $sisa detik' : _pesan,
                      aktif: bisaMencoba,
                      onSubmitted: _buka,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: bisaMencoba ? _buka : null,
                      child: const Text('Buka aplikasi'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class KolomPin extends StatelessWidget {
  const KolomPin({
    super.key,
    required this.controller,
    required this.label,
    this.pesan,
    this.aktif = true,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label;
  final String? pesan;
  final bool aktif;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: aktif,
    obscureText: true,
    enableSuggestions: false,
    autocorrect: false,
    textInputAction: onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    keyboardType: TextInputType.number,
    maxLength: 6,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: label, errorText: pesan),
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
  );
}
