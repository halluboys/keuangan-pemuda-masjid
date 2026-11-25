import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../komponen.dart';

class PangkasFoto extends StatefulWidget {
  const PangkasFoto({super.key, required this.foto});

  final Uint8List foto;

  @override
  State<PangkasFoto> createState() => _PangkasFotoState();
}

class _PangkasFotoState extends State<PangkasFoto> {
  static const _hasil = 512;
  final _transformasi = TransformationController();
  ui.Image? _foto;
  bool _gagal = false;
  bool _sibuk = false;
  double _bingkai = 0;
  double _skalaFoto = 1;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.foto);
      try {
        final foto = (await codec.getNextFrame()).image;
        if (!mounted) {
          foto.dispose();
          return;
        }
        setState(() => _foto = foto);
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => _gagal = true);
    }
  }

  @override
  void dispose() {
    _foto?.dispose();
    _transformasi.dispose();
    super.dispose();
  }

  Future<void> _simpan(ui.Image foto) async {
    setState(() => _sibuk = true);
    try {
      final asal = Rect.fromPoints(
        _transformasi.toScene(Offset.zero) / _skalaFoto,
        _transformasi.toScene(Offset(_bingkai, _bingkai)) / _skalaFoto,
      );
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        foto,
        asal,
        Rect.fromLTWH(0, 0, _hasil.toDouble(), _hasil.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final gambar = recorder.endRecording();
      try {
        final potongan = await gambar.toImage(_hasil, _hasil);
        try {
          final piksel = await potongan.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          final hasil = img.encodeJpg(
            img.Image.fromBytes(
              width: _hasil,
              height: _hasil,
              bytes: piksel!.buffer,
              numChannels: 4,
            ),
            quality: 85,
          );
          if (mounted) Navigator.pop(context, hasil);
        } finally {
          potongan.dispose();
        }
      } finally {
        gambar.dispose();
      }
    } catch (e) {
      if (mounted) kabar(context, pesanError(e));
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  Widget _pemilih(ui.Image foto) => LayoutBuilder(
    builder: (context, batas) {
      final bingkai = math.min(
        math.min(batas.maxWidth, batas.maxHeight),
        320.0,
      );
      final skala = bingkai / math.min(foto.width, foto.height);
      final lebar = foto.width * skala;
      final tinggi = foto.height * skala;
      if (_bingkai != bingkai) {
        _bingkai = bingkai;
        _skalaFoto = skala;
        _transformasi.value = Matrix4.translationValues(
          (bingkai - lebar) / 2,
          (bingkai - tinggi) / 2,
          0,
        );
      }
      return Center(
        child: SizedBox.square(
          dimension: bingkai,
          child: ClipOval(
            child: InteractiveViewer(
              transformationController: _transformasi,
              constrained: false,
              minScale: 1,
              maxScale: 4,
              child: SizedBox(
                width: lebar,
                height: tinggi,
                child: RawImage(image: foto, fit: BoxFit.fill),
              ),
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final foto = _foto;
    return Scaffold(
      appBar: AppBar(title: const Text('Sesuaikan foto profil')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Geser foto dan cubit untuk memperbesar atau memperkecil.',
              ),
              const SizedBox(height: 12),
              Expanded(
                child: foto != null
                    ? _pemilih(foto)
                    : Center(
                        child: _gagal
                            ? const Text(
                                'Foto tidak dapat dibuka. Kembali dan pilih foto lain.',
                              )
                            : const CircularProgressIndicator(),
                      ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: foto == null || _sibuk ? null : () => _simpan(foto),
                child: const Text('Gunakan foto ini'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
