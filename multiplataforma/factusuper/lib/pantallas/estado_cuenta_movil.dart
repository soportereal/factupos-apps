// FactuMóvil — Cliente › «Estado de cuenta» (MC-010) (#3957, dueño 2-dic-2026: «Siga recursive»). Réplica del
// componente compartido de la web (components/shared/cxc/enviar_estado_cuenta, EnviarEstadoCuenta):
//   · Tipo: «Solo documentos pendientes» (marcado, #2618) o «Estado de cuenta completo».
//   · Correo adicional opcional.
//   · Enviar por correo · Enviar por WhatsApp de la empresa (gris sin parámetro 221 + número vinculado) ·
//     Compartir (el PDF a la hoja de compartir del equipo: no depende del 221).
// Todo pasa por apis/shared/venta/factusuper/estado_cuenta_paso.php, que corre los MISMOS archivos de la web.
part of 'caja.dart';

const _fmRutaEstadoCuenta =
    '/apis/shared/venta/factusuper/estado_cuenta_paso.php';

extension _EstadoCuentaMovil on _EstadoCaja {
  Future<void> _fmEstadoCuenta() async {
    final c = doc.cliente;
    final cod = _fmT(c['codigo']);
    if (cod.isEmpty || cod.toUpperCase() == 'SN' || cod == '0') {
      _aviso('Seleccioná un cliente para ver su estado de cuenta', error: true);
      return;
    }
    final nombre = _fmT(c['comercial']).isNotEmpty
        ? _fmT(c['comercial'])
        : (_fmT(c['nombre']).isNotEmpty ? _fmT(c['nombre']) : cod);
    // ¿WhatsApp de la empresa? En silencio: si no hay conexión o falla, el botón queda gris.
    var waActivo = false;
    try {
      final j =
          await Conexion(
            llave: widget.config.llave,
            cajero: widget.cajero.usuario,
          ).post(
            '$_fmRutaEstadoCuenta?paso=wa_activo',
            const {},
            espera: const Duration(seconds: 8),
          );
      waActivo = j['activo'] == true;
    } catch (_) {}
    if (!mounted) return;
    final r = await _fmDialogoEstadoCuenta(cod, nombre, waActivo);
    if (r == null) return;
    final (canal, completo, extra) = r;
    if (canal == 'compartir') {
      await _fmEstadoCuentaCompartir(cod, nombre, completo);
      return;
    }
    final cuerpo = <String, dynamic>{'cliente': cod};
    final String paso;
    if (completo) {
      paso = 'completo';
      cuerpo['monedas'] = ['CRC'];
      cuerpo['canal'] = canal;
    } else {
      paso = canal == 'whatsapp' ? 'wa_pend' : 'correo_pend';
      cuerpo['moneda'] = 'CRC';
    }
    if (extra.isNotEmpty) cuerpo['email_adicional'] = extra;
    final j = await _fmPost(
      '$_fmRutaEstadoCuenta?paso=$paso',
      cuerpo,
      canal == 'whatsapp' ? 'Enviando por WhatsApp…' : 'Enviando por correo…',
    );
    if (j == null) return;
    // «Completo» contesta una entrada por moneda: alguna puede fallar aunque la respuesta diga success.
    final fallos = [
      for (final x in (j['resultados'] as List? ?? const []))
        if (x is Map && x['success'] != true)
          _fmT(x['error']).isNotEmpty ? _fmT(x['error']) : _fmT(x['message']),
    ];
    final via = canal == 'whatsapp' ? 'WhatsApp' : 'correo';
    _aviso(
      fallos.isEmpty
          ? 'Estado de cuenta enviado por $via'
          : 'No se pudo enviar por $via: ${fallos.join(' · ')}',
      error: fallos.isNotEmpty,
    );
  }

  Future<void> _fmEstadoCuentaCompartir(
    String cod,
    String nombre,
    bool completo,
  ) async {
    final j = await _fmPost(
      '$_fmRutaEstadoCuenta?paso=${completo ? 'pdf_completo' : 'pdf_pend'}',
      {'cliente': cod, 'moneda': 'CRC'},
      'Generando PDF…',
    );
    final b64 = _fmT(j?['content']);
    if (j == null) return;
    if (b64.isEmpty) {
      _aviso('El servidor no pudo generar el PDF.', error: true);
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final f = File(
        '${dir.path}${Platform.pathSeparator}Estado_Cuenta_${cod.replaceAll(RegExp(r'[^\w\-]'), '_')}_CRC.pdf',
      );
      await f.writeAsBytes(base64Decode(b64));
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: 'application/pdf')],
          text: 'Estado de cuenta de $nombre (CRC)',
        ),
      );
    } catch (e) {
      _aviso('No se pudo compartir el estado de cuenta: $e', error: true);
    }
  }

  /// MC-010. → (canal: correo|whatsapp|compartir, completo, correo adicional) o null.
  Future<(String, bool, String)?> _fmDialogoEstadoCuenta(
    String cod,
    String nombre,
    bool waActivo,
  ) {
    final extraCtl = TextEditingController();
    final correoOk = RegExp(r'^[^@\s,;]+@[^@\s,;]+\.[^@\s,;]+$');
    return showDialog<(String, bool, String)>(
      context: context,
      builder: (ctx) {
        var completo = false;
        String? errExtra;
        return StatefulBuilder(
          builder: (ctx, poner) {
            void salir(String canal) {
              final e = extraCtl.text.trim();
              if (canal == 'correo' && e.isNotEmpty && !correoOk.hasMatch(e)) {
                poner(() => errExtra = 'Correo no válido');
                return;
              }
              Navigator.pop(ctx, (canal, completo, canal == 'correo' ? e : ''));
            }

            Widget tipo(bool v, String t, String d) => RadioListTile<bool>(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: v,
              title: Text(
                t,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(d),
            );
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.description_outlined, color: Color(0xFF0284C7)),
                  SizedBox(width: 8),
                  Expanded(child: Text('Estado de cuenta')),
                  Text(
                    'MC-010',
                    style: TextStyle(fontSize: 10, color: _Fm.suave),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$cod — $nombre',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    RadioGroup<bool>(
                      groupValue: completo,
                      onChanged: (x) => poner(() => completo = x ?? false),
                      child: Column(
                        children: [
                          tipo(
                            false,
                            'Solo documentos pendientes',
                            'Lista de facturas por cobrar',
                          ),
                          tipo(
                            true,
                            'Estado de cuenta completo',
                            'Historial de movimientos (documentos + pagos)',
                          ),
                        ],
                      ),
                    ),
                    TextField(
                      controller: extraCtl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: 'Correo adicional (opcional)',
                        errorText: errExtra,
                      ),
                      onChanged: (_) {
                        if (errExtra != null) poner(() => errExtra = null);
                      },
                    ),
                    if (!waActivo)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'WhatsApp de la empresa deshabilitado: active el parámetro 221 y vincule el WhatsApp de la empresa por QR. «Compartir» sí funciona.',
                          style: TextStyle(
                            color: Color(0xFFB45309),
                            fontSize: 12,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actionsOverflowDirection: VerticalDirection.up,
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancelar'),
                ),
                OutlinedButton.icon(
                  onPressed: () => salir('compartir'),
                  icon: const Icon(Icons.share),
                  label: const Text('Compartir'),
                ),
                Tooltip(
                  message: waActivo ? '' : 'Active el parámetro 221 y vincule el WhatsApp de la empresa por QR',
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                    ),
                    onPressed: waActivo ? () => salir('whatsapp') : null,
                    icon: const Icon(Icons.chat_outlined),
                    label: const Text('WhatsApp'),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => salir('correo'),
                  icon: const Icon(Icons.email_outlined),
                  label: const Text('Correo'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(
      // 🪤 no se libera al cerrar: la ventana todavía se está animando y usa el campo.
      () => Future<void>.delayed(const Duration(seconds: 1), extraCtl.dispose),
    );
  }
}
