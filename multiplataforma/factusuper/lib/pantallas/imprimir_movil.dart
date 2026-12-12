// FactuMóvil — Procesar (PM-001) › IMPRIMIR y OTROS (#3957, dueño 2-dic-2026: «Siga recursive»). Réplica de la web
// (components/factumovil/procesar: «Imprimir: POS · Pantalla · Ticket · PDF» y «Otros: Guardar · Histórico»):
//   · POS     → el tiquete de cotización por la impresora de la estación (Proformas.imprimirCotizacion), SIN internet.
//   · Ticket  → ese MISMO texto en pantalla (fm_cotizacion_tiquete_ver de la web), SIN internet.
//   · Pantalla→ guarda en el servidor y abre el PDF de la cotización (el mismo de la web) en el visor del equipo.
//   · PDF     → guarda y entrega el PDF para guardarlo o mandarlo (la hoja de compartir del sistema = «Descargar»).
//   · Guardar → la cotización queda en el equipo (el mismo «Guardar» del pie).
//   · Histórico (MV-008 / FmCotizacionHistorico) → guarda → valida existencias → archiva (CotizaMadre + salida de
//     inventario COT) → imprime original + copias → pantalla limpia. Gris si la empresa no lo tiene (parámetro 29).
part of 'caja.dart';

bool _fmArchivarOriginal = true;
int _fmArchivarCopias = 0;

/// El tiquete trae códigos de la impresora (ESC/POS): fuera, para leerlo en pantalla (fmLimpiarEscPos de la web).
String _fmSinEscPos(String s) => s
    .replaceAll(RegExp('\x1B[@!=a-zA-Z][\x00-\xFF]{0,2}'), '')
    .replaceAll(RegExp('\x1D[a-zA-Z!][\x00-\xFF]{0,2}'), '')
    .replaceAll(RegExp('[\x00-\x09\x0B\x0C\x0E-\x1F]'), '');

extension _ImprimirMovil on _EstadoCaja {
  /// El paquete de la cotización tal como está en pantalla (sin pagos), o null si no se pudo armar.
  Map<String, dynamic>? _fmPaqueteCotizacion() {
    try {
      return doc.paquete(
        pagos: const [],
        vuelto: 0,
        imprimir: false,
        transaccionId: uuidV4(),
        cuando: DateTime.now(),
      );
    } catch (e) {
      _aviso('No se pudo armar el documento: $e', error: true);
      return null;
    }
  }

  String get _fmNumeroLocal => doc.proformaOrigen ?? 'PRELIMINAR';

  Future<void> _fmImprimirPos() async {
    final pq = _fmPaqueteCotizacion();
    if (pq == null) return;
    final e = await _proformas.imprimirCotizacion(pq, _fmNumeroLocal);
    _aviso(
      e.isEmpty
          ? 'Cotización enviada a la impresora'
          : 'No se pudo imprimir: $e',
      error: e.isNotEmpty,
    );
  }

  Future<void> _fmVerTicket() async {
    final pq = _fmPaqueteCotizacion();
    if (pq == null) return;
    final texto = _fmSinEscPos(_proformas.textoCotizacion(pq, _fmNumeroLocal));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        titlePadding: EdgeInsets.zero,
        title: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          decoration: const BoxDecoration(
            color: _Fm.navy1,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Row(
            children: [
              const Icon(Icons.receipt_long, color: Colors.white),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Tiquete', style: TextStyle(color: Colors.white)),
              ),
              IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ],
          ),
        ),
        content: SingleChildScrollView(
          child: SelectableText(
            texto,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: [
                'Consolas',
                'Courier New',
                'DejaVu Sans Mono',
                'Roboto Mono',
              ],
              fontSize: 11,
              color: Color(0xFF0F2438),
            ),
          ),
        ),
      ),
    );
  }

  /// Guarda en el servidor y baja el PDF de la cotización a un archivo temporal. → ruta, o null.
  Future<String?> _fmPdfServidor() async {
    final g = await _fmEnviar('guardar');
    if (g == null) return null;
    final numero = _fmT(g['numero']);
    final j = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_paso.php?paso=pdf',
      {'numero': numero},
      'Generando PDF…',
    );
    final b64 = _fmT(j?['content']);
    if (j == null || b64.isEmpty) {
      _aviso(
        'La cotización quedó guardada en el servidor (N.º ${numero.replaceFirst(RegExp(r'^0+'), '')}) pero no se pudo generar el PDF.',
        error: true,
      );
      return null;
    }
    try {
      final dir = await getTemporaryDirectory();
      final arch = _fmT(j['filename']).isNotEmpty
          ? _fmT(j['filename'])
          : 'Cotizacion_$numero.pdf';
      final f = File(
        '${dir.path}${Platform.pathSeparator}${arch.replaceAll(RegExp(r'[^\w.\-]'), '_')}',
      );
      await f.writeAsBytes(base64Decode(b64));
      // Como la web (fm_cotizacion_limpiar_tras_accion): ya guardada, la pantalla queda limpia.
      await _fmLimpiar();
      return f.path;
    } catch (e) {
      _aviso('No se pudo guardar el PDF en el equipo: $e', error: true);
      return null;
    }
  }

  Future<void> _fmVerPantalla() async {
    final p = await _fmPdfServidor();
    if (p == null) return;
    try {
      final r = await OpenFilex.open(p);
      if (r.type != ResultType.done) {
        _aviso('No hay una app para abrir PDF: ${r.message}', error: true);
      }
    } catch (e) {
      _aviso('No se pudo abrir el PDF: $e', error: true);
    }
  }

  Future<void> _fmDescargarPdf() async {
    final p = await _fmPdfServidor();
    if (p == null) return;
    try {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(p, mimeType: 'application/pdf')]),
      );
    } catch (e) {
      _aviso('No se pudo entregar el PDF: $e', error: true);
    }
  }

  // ═══ Histórico (archivar) ═══
  bool get _fmPuedeArchivar => widget.datos.param(29, '0') == '1';

  Future<void> _fmArchivar() async {
    final pq = _fmPaqueteCotizacion();
    if (pq == null) return;
    final elegido = await _fmDialogoArchivar();
    if (elegido == null) return;
    final g = await _fmEnviar('guardar');
    if (g == null) return;
    final numero = _fmT(g['numero']);
    final guardada =
        'La cotización quedó guardada en el servidor (N.º ${numero.replaceFirst(RegExp(r'^0+'), '')})';
    // 1) Existencias (cotizacion_stock_validar.php, igual que la web)
    final s = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_paso.php?paso=stock',
      {'numero': numero},
      'Verificando existencias…',
    );
    if (s == null) {
      _aviso('$guardada pero no se archivó.', error: true);
      return;
    }
    // 2) Archivar (cotizacion_historico_enviar.php)
    final est = (pq['estacion'] as Map?) ?? const {};
    final h = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_paso.php?paso=historico',
      {
        'numero': numero,
        'oficina': _fmT(est['oficina']),
        'caja': _fmT(est['caja']),
        'usuario_codigo': widget.cajero.usuario,
      },
      'Guardando en histórico…',
    );
    if (h == null) {
      _aviso('$guardada pero no se archivó.', error: true);
      return;
    }
    await _fmLimpiar();
    // 3) Imprimir original + copias (el número pudo cambiar al archivar: el de la respuesta)
    final copias = (elegido.$1 ? 1 : 0) + elegido.$2;
    final nArch = _fmT(h['numero']).isNotEmpty ? _fmT(h['numero']) : numero;
    var errImp = '';
    for (var i = 0; i < copias && errImp.isEmpty; i++) {
      errImp = await _proformas.imprimirCotizacion(pq, nArch);
    }
    _aviso(
      'Cotización archivada en histórico'
      '${errImp.isNotEmpty ? ' · no se imprimió: $errImp' : ''}',
      error: errImp.isNotEmpty,
    );
  }

  /// Ventana de archivar (cliente, ítems, total + original/copias como MFM-PED). → (original, copias) o null.
  Future<(bool, int)?> _fmDialogoArchivar() {
    final c = doc.cliente;
    final t = doc.totales;
    final cliente =
        '${_fmT(c['codigo']).isEmpty ? 'SN' : _fmT(c['codigo'])} — ${_fmT(c['comercial']).isNotEmpty ? _fmT(c['comercial']) : (_fmT(c['nombre']).isNotEmpty ? _fmT(c['nombre']) : 'CLIENTE GENERAL')}';
    return showDialog<(bool, int)>(
      context: context,
      builder: (ctx) {
        var original = _fmArchivarOriginal;
        var copias = _fmArchivarCopias.clamp(0, 4);
        return StatefulBuilder(
          builder: (ctx, poner) {
            final total = (original ? 1 : 0) + copias;
            final partes = [
              if (original) '1 original',
              if (copias > 0) '$copias ${copias == 1 ? 'copia' : 'copias'}',
            ];
            Widget dato(String k, String v) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 70,
                    child: Text(k, style: const TextStyle(color: _Fm.suave)),
                  ),
                  Expanded(
                    child: Text(
                      v,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            );
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.archive_outlined, color: Color(0xFF6B7280)),
                  SizedBox(width: 8),
                  Expanded(child: Text('Archivar a histórico')),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  dato('Cliente', cliente),
                  dato(
                    'Artículos',
                    t.articulos == t.articulos.roundToDouble()
                        ? '${t.articulos.toInt()}'
                        : fmt(t.articulos),
                  ),
                  dato('Total', '${simboloMoneda(doc.moneda)}${fmt(t.total)}'),
                  const SizedBox(height: 4),
                  const Text(
                    'Se verifica la existencia y se rebaja del inventario.',
                    style: TextStyle(color: _Fm.suave, fontSize: 12),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Imprimir la original'),
                    value: original,
                    onChanged: (v) => poner(() => original = v),
                  ),
                  Row(
                    children: [
                      const Expanded(child: Text('Copias extra')),
                      IconButton(
                        onPressed: copias > 0
                            ? () => poner(() => copias--)
                            : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text(
                        '$copias',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      IconButton(
                        onPressed: copias < 4
                            ? () => poner(() => copias++)
                            : null,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  Text(
                    total > 0
                        ? 'Se imprime ${partes.join(' + ')} = $total tiquete${total == 1 ? '' : 's'}.'
                        : 'Se archiva SIN imprimir.',
                    style: const TextStyle(color: _Fm.suave, fontSize: 13),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () {
                    _fmArchivarOriginal = original;
                    _fmArchivarCopias = copias;
                    Navigator.pop(ctx, (original, copias));
                  },
                  child: const Text('Archivar'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
