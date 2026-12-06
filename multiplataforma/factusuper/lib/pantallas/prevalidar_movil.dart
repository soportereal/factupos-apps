// FactuMóvil — REVISIÓN ANTES DEL COBRO (#3957, dueño 3-dic-2026: «Si»). Réplica del gate PREPAGO de la web
// (components/factumovil/venta_prepago → modal de errores MRE-001): con internet, la venta YA COBRADA se manda a
// apis/shared/venta/factusuper/venta_prevalidar.php, que corre lo MISMO que va a frenarla en el servidor
// (venta_guardas_previas: CAByS, lo que Hacienda rechazaría, crédito a 0 días… + existencias del parámetro 50).
//   · Con errores → la lista (MRE-001) y la venta NO se guarda: sigue en pantalla para corregirla.
//   · Sin internet, sin respuesta o el servidor no pudo revisar → sigue como siempre (a la cola; el servidor revisa igual
//     al procesar). La app nunca deja de vender por no poder revisar.
part of 'caja.dart';

const _rutaPrevalidar = '/apis/shared/venta/factusuper/venta_prevalidar.php';

extension _PrevalidarMovil on _EstadoCaja {
  /// → true = la venta se puede guardar.
  Future<bool> _fmPrevalidar(Map<String, dynamic> pq) async {
    final con = Conexion(
      llave: widget.config.llave,
      cajero: widget.cajero.usuario,
    );
    var abierto = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              SizedBox(width: 14),
              Expanded(child: Text('Revisando la venta…')),
            ],
          ),
        ),
      ),
    ).whenComplete(() => abierto = false);
    Map<String, dynamic>? j;
    try {
      j = await con.post(
        _rutaPrevalidar,
        pq,
        espera: const Duration(seconds: 12),
      );
    } catch (_) {
      j = null; // sin red o sin respuesta: la cola y el servidor se encargan
    } finally {
      con.cerrar();
      if (mounted && abierto) Navigator.of(context, rootNavigator: true).pop();
    }
    if (j == null || j['success'] != true || j['ok'] != false) return true;
    final errores = [
      for (final e in (j['errores'] as List?) ?? const []) '$e'.trim(),
    ].where((e) => e.isNotEmpty).toList();
    if (!mounted) return false;
    await _fmErroresPrevios(
      errores.isEmpty ? ['El servidor no aceptaría esta venta.'] : errores,
    );
    return false;
  }

  /// MRE-001: la lista de lo que impide facturar.
  Future<void> _fmErroresPrevios(List<String> errores) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      titlePadding: EdgeInsets.zero,
      title: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        decoration: const BoxDecoration(
          color: Color(0xFF991B1B),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Row(
          children: [
            const Icon(Icons.block, color: Colors.white),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'No se puede facturar',
                style: TextStyle(color: Colors.white),
              ),
            ),
            _fmEtiqueta('MRE-001', const Color(0x33FFFFFF), Colors.white),
            IconButton(
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ],
        ),
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final e in errores)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Marca.rojo,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: SelectableText(e)),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              const Text(
                'La venta NO se guardó: sigue en pantalla para corregirla.',
                style: TextStyle(
                  color: Marca.tintaSuave,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );
}
