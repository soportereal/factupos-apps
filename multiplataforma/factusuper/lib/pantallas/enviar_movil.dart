// FactuMóvil — Procesar (PM-001) › ENVIAR: «Pedido», «A Cajas», «Correo», «WhatsApp», «Compartir», «Consumo de Personal» y «Cargar a convenio» (#3957, dueño 2-dic-2026: «dale, arrancá con Pedido y
// A Cajas»). Réplica de la web (modules/factumovil fm_cotizacion_procesar 'enviar-pedido' / 'enviar-cajas'):
//   · Pedido  → primero MFM-PED (¿imprimir la original? + copias 0–4, recuerda la última elección) → envía.
//   · A Cajas → envía directo (gris sin el permiso 123, como la web).
// 🔑 En la app la cotización vive en el EQUIPO: el servidor (apis/shared/venta/factusuper/cotizacion_enviar.php) la graba
//    con la misma pieza de la venta y hace lo mismo que la web (pedido = cotizacion_enviar_pedido · cajas = Estado 4).
//    Necesita conexión. El mismo envío lleva SIEMPRE el mismo transaccionId: si se cortó y se reintenta, el servidor no
//    lo graba dos veces. Al salir bien, la pantalla queda limpia (y la cotización guardada de donde salió, se quita).
//   · Cotización ABIERTA DEL SERVIDOR (doc.cotizacionServidor) o ya guardada desde acá: el servidor REEMPLAZA esa misma
//     (mismo número) en vez de grabar otra. Tras «guardar» el documento queda enlazado a su número.
//   · Correo / WhatsApp → primero se GUARDA en el servidor (destino «guardar» → número) y después cotizacion_paso.php
//     corre los MISMOS archivos de la web (cotizacion_correo_enviar.php / cotizacion_whatsapp_enviar.php).
part of 'caja.dart';

/// La última elección de MFM-PED (la web la guarda en localStorage; acá dura lo que dure la app abierta).
String _fmT(Object? v) => '${v ?? ''}'.trim();

bool _fmPedidoOriginal = true;
int _fmPedidoCopias = 0;

extension _EnviarMovil on _EstadoCaja {
  Future<void> _fmEnviarPedido() async {
    final elegido = await _fmDialogoPedido();
    if (elegido == null) return;
    final r = await _fmEnviar('pedido');
    if (r == null) return;
    final ped = _fmT(r['pedido_numero']);
    final corto = _fmT(r['pedido_corto']);
    final copias = (elegido.$1 ? 1 : 0) + elegido.$2;
    var errImp = '';
    for (var i = 0; i < copias && errImp.isEmpty; i++) {
      errImp = await _proformas.imprimirCotizacion(
        r['_pq'] as Map<String, dynamic>,
        ped.isNotEmpty ? ped : _fmT(r['numero']),
      );
    }
    _aviso(
      'Pedido enviado${corto.isNotEmpty ? ' — N.º $corto' : ''}'
      '${errImp.isNotEmpty ? ' · no se imprimió: $errImp' : ''}',
      error: errImp.isNotEmpty,
    );
  }

  Future<void> _fmEnviarCajas() async {
    final r = await _fmEnviar('cajas');
    if (r == null) return;
    _aviso(
      'Enviado a cajas — N.º ${_fmT(r['numero']).replaceFirst(RegExp(r'^0+'), '')}',
    );
  }

  /// Arma el paquete y lo manda a cotizacion_enviar.php. Si salió bien y no es «guardar», deja la pantalla limpia.
  /// → la respuesta del servidor (+ `_pq`), o null.
  Future<Map<String, dynamic>?> _fmEnviar(String destino) async {
    final Map<String, dynamic> pq;
    try {
      pq = doc.paquete(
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
    final j = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_enviar.php',
      {'destino': destino, 'paquete': pq},
      switch (destino) {
        'pedido' => 'Enviando pedido…',
        'cajas' => 'Enviando a cajas…',
        _ => 'Guardando la cotización…',
      },
    );
    if (j == null) return null;
    if (destino != 'guardar') {
      await _fmLimpiar();
    } else if (_fmT(j['numero']).length == 20) {
      // Ya vive en el servidor: lo próximo que se mande (otro PDF, el WhatsApp, Pedido…) REEMPLAZA esa misma, no graba otra.
      _cambio(() => doc.cotizacionServidor = _fmT(j['numero']));
    }
    return {...j, '_pq': pq};
  }

  /// POST con espera y «Reintentar». Reintentar manda el MISMO cuerpo (mismo transaccionId): si el primero sí llegó,
  /// el servidor no lo repite. → la respuesta con success, o null si el usuario desistió.
  Future<Map<String, dynamic>?> _fmPost(
    String ruta,
    Map<String, dynamic> cuerpo,
    String espera,
  ) async {
    final con = Conexion(
      llave: widget.config.llave,
      cajero: widget.cajero.usuario,
    );
    while (mounted) {
      Map<String, dynamic>? j;
      String error = '';
      _fmEspera(espera);
      try {
        j = await con.post(ruta, cuerpo, espera: const Duration(seconds: 60));
      } on ErrorConexion catch (e) {
        error = e.sinInternet
            ? 'Para enviar se necesita conexión. El documento sigue en pantalla.'
            : e.mensaje;
      } catch (e) {
        error = '$e';
      }
      if (mounted) Navigator.of(context).pop();
      if (!mounted) return null;
      if (j != null && j['success'] == true) return j;
      if (j != null && j['origenCerrado'] == true) {
        // La cotización del servidor ya se facturó o archivó: se suelta el enlace y el siguiente envío sale como nuevo.
        _cambio(() => doc.cotizacionServidor = null);
        await avisoDialogo(context, 'No se pudo enviar', _fmT(j['error']));
        return null;
      }
      if (j != null) {
        error = _fmT(j['error']).isEmpty
            ? 'No se pudo enviar'
            : _fmT(j['error']);
      }
      final otra = await confirmar(
        context,
        'No se pudo enviar',
        error,
        'Reintentar',
      );
      if (!otra) return null;
    }
    return null;
  }

  /// Pantalla limpia tras enviar; la cotización guardada en el equipo de donde salió, se quita (como la web recarga).
  Future<void> _fmLimpiar() async {
    final deProforma = doc.proformaOrigen;
    doc.proformaOrigen = null;
    _cambio(() {
      doc.nuevo();
      _sel = -1;
    });
    if (deProforma != null) {
      await _proformas.quitar(deProforma);
      await _pintarEspera();
    }
  }

  // ═══ Correo (ClienteCotizacionEnviarEmail de la web) ═══
  Future<void> _fmEnviarCorreo() async {
    final c = doc.cliente;
    List<String> partir(Object? v) => '${v ?? ''}'
        .split(RegExp(r'[,;\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final generico = ['', 'SN', '0'].contains(_fmT(c['codigo']).toUpperCase());
    final grupos = <(String, List<String>, bool)>[];
    if (!generico) {
      final vistos = <String>{};
      for (final (lbl, k, marcado) in [
        ('Email factura', 'email_factura', true),
        ('Email general', 'email_general', false),
        ('Email cobro', 'email_cobro', false),
      ]) {
        final l = partir(c[k])
            .where((e) => vistos.add(e.toLowerCase()))
            .toList();
        if (l.isNotEmpty) grupos.add((lbl, l, marcado));
      }
    }
    final correos = await _fmDialogoCorreo(grupos);
    if (correos == null) return;
    final g = await _fmEnviar('guardar');
    if (g == null) return;
    final numero = _fmT(g['numero']);
    final j = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_paso.php?paso=correo',
      {'numero': numero, 'email': correos.join(',')},
      'Enviando correo…',
    );
    if (j == null) {
      _aviso(
        'La cotización quedó guardada en el servidor (N.º ${numero.replaceFirst(RegExp(r'^0+'), '')}) pero el correo no salió.',
        error: true,
      );
      return;
    }
    await _fmLimpiar();
    _aviso('Correo enviado a ${correos.length} destinatario(s)');
  }

  /// La ventana de correos: los del cliente (factura marcado) + uno escrito a mano. → lista, o null si canceló.
  Future<List<String>?> _fmDialogoCorreo(
    List<(String, List<String>, bool)> grupos,
  ) {
    final marcados = <String>{
      for (final g in grupos)
        if (g.$3) ...g.$2,
    };
    final extra = TextEditingController();
    final valido = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    String error = '';
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, poner) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.mail_outline, color: Color(0xFF3B9BE0)),
              SizedBox(width: 8),
              Expanded(child: Text('Enviar por correo')),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (grupos.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'El cliente no tiene correos registrados. Escribí uno abajo.',
                        style: TextStyle(color: _Fm.suave),
                      ),
                    ),
                  for (final g in grupos) ...[
                    Text(
                      g.$1,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _Fm.suave,
                      ),
                    ),
                    for (final e in g.$2)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(e),
                        value: marcados.contains(e),
                        onChanged: (v) => poner(
                          () =>
                              v == true ? marcados.add(e) : marcados.remove(e),
                        ),
                      ),
                  ],
                  TextField(
                    controller: extra,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Otro correo (opcional)',
                      hintText: 'nombre@correo.com',
                    ),
                  ),
                  if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        error,
                        style: const TextStyle(color: Color(0xFFB91C1C)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final escritos = extra.text
                    .split(RegExp(r'[,;\s]+'))
                    .map((e) => e.trim())
                    .where((e) => e.isNotEmpty)
                    .toList();
                final malos = escritos.where((e) => !valido.hasMatch(e));
                if (malos.isNotEmpty) {
                  return poner(
                    () => error = 'Correo no válido: ${malos.join(', ')}',
                  );
                }
                final todos = <String>{...marcados, ...escritos}.toList();
                if (todos.isEmpty) {
                  return poner(
                    () => error = 'Seleccioná o escribí al menos un correo',
                  );
                }
                Navigator.pop(ctx, todos);
              },
              child: const Text('Enviar'),
            ),
          ],
        ),
      ),
    );
  }

  // ═══ WhatsApp directo (#1607 de la web): número de la empresa + PDF adjunto ═══
  Future<void> _fmEnviarWhatsApp() async {
    final c = doc.cliente;
    if (['', 'SN', '0'].contains(_fmT(c['codigo']).toUpperCase())) {
      _aviso(
        'Elegí un cliente: el cliente genérico no recibe WhatsApp',
        error: true,
      );
      return;
    }
    final nombre = _fmT(c['comercial']).isNotEmpty
        ? _fmT(c['comercial'])
        : (_fmT(c['nombre']).isNotEmpty ? _fmT(c['nombre']) : 'el cliente');
    // Manda un WhatsApp REAL y no tiene vuelta atrás: se confirma antes (igual que la web).
    if (!await confirmar(
      context,
      'Enviar por WhatsApp',
      'Se enviará la cotización con el PDF adjunto por WhatsApp a $nombre, al teléfono de su ficha, desde el número de la empresa.',
      'Enviar',
    )) {
      return;
    }
    final g = await _fmEnviar('guardar');
    if (g == null) return;
    final numero = _fmT(g['numero']);
    final j = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_paso.php?paso=whatsapp',
      {'numero': numero, 'origen': 'A'},
      'Enviando por WhatsApp…',
    );
    if (j == null) {
      _aviso(
        'La cotización quedó guardada en el servidor (N.º ${numero.replaceFirst(RegExp(r'^0+'), '')}) pero el WhatsApp no salió.',
        error: true,
      );
      return;
    }
    await _fmLimpiar();
    final tel = _fmT(j['telefono']).replaceFirst(RegExp(r'^506'), '');
    _aviso(
      j['duplicado'] == true
          ? 'Ya estaba en cola para el $tel'
          : 'En cola: sale en menos de un minuto al $tel',
    );
  }

  // ═══ Compartir (fm_cotizacion_compartir de la web): el PDF como ARCHIVO por WhatsApp/Telegram del vendedor ═══
  // 🔑 Como la web: archivo, no link (el link pide sesión y al cliente le daría 401).
  Future<void> _fmEnviarCompartir() async {
    final c = doc.cliente;
    final nombre = _fmT(c['comercial']).isNotEmpty
        ? _fmT(c['comercial'])
        : (_fmT(c['nombre']).isNotEmpty ? _fmT(c['nombre']) : 'Cliente');
    final total = doc.totales.total;
    final moneda = simboloMoneda(doc.moneda);
    final g = await _fmEnviar('guardar');
    if (g == null) return;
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
      return;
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
      await _fmLimpiar();
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: 'application/pdf')],
          title: 'Cotización #$numero',
          text: 'Cotización para $nombre\nTotal: $moneda${fmt(total)}',
        ),
      );
    } catch (e) {
      _aviso('No se pudo compartir el PDF: $e', error: true);
    }
  }

  // ═══ Consumo de Personal (MFM-CON #1976 de la web): a la cuenta del empleado = el cliente del documento ═══
  Future<void> _fmEnviarConsumo() async {
    final c = doc.cliente;
    final cod = _fmT(c['codigo']);
    if (['', 'SN', '0'].contains(cod.toUpperCase())) {
      _aviso('Primero elegí el cliente del empleado', error: true);
      return;
    }
    final imprimir = await _fmDialogoConsumo('$cod · ${_fmT(c['nombre'])}');
    if (imprimir == null) return;
    final g = await _fmEnviar('guardar');
    if (g == null) return;
    final numero = _fmT(g['numero']);
    final j = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_paso.php?paso=consumo',
      {
        'accion': 'registrar',
        'numero': numero,
        'cliente': cod,
        'imprimir': imprimir,
      },
      'Anotando a la cuenta del empleado…',
    );
    if (j == null) {
      _aviso(
        'La cotización quedó guardada en el servidor (N.º ${numero.replaceFirst(RegExp(r'^0+'), '')}) pero no se anotó a la cuenta del empleado.',
        error: true,
      );
      return;
    }
    await _fmLimpiar();
    final avisos = [
      if (j['correo'] is Map && (j['correo'] as Map)['ok'] != true)
        'no se pudo mandar el correo',
      if (j['impresion'] is Map && (j['impresion'] as Map)['ok'] != true)
        'no se pudo imprimir',
    ];
    final quien = _fmT(j['cliente']).isNotEmpty
        ? _fmT(j['cliente'])
        : 'el empleado';
    _aviso(
      'Anotado a la cuenta de $quien${avisos.isEmpty ? '' : ', pero ${avisos.join(' y ')}'}',
      error: avisos.isNotEmpty,
    );
  }

  // ═══ Cargar a convenio (MV-123 de la web, #4093): el cliente del documento = el EMPLEADO; lo paga la EMPRESA ═══
  // Lista de empresas → se toca una → Procesar. La cotización se graba en el servidor y pasa a Estado 8; se factura
  // después, junta y a crédito, desde Liquidación de convenios (VE-035). Con «Imprimir» sale el comprobante de convenio.
  Future<void> _fmEnviarConvenio() async {
    final c = doc.cliente;
    final cod = _fmT(c['codigo']);
    if (['', 'SN', '0'].contains(cod.toUpperCase())) {
      _aviso('Primero elegí el cliente del empleado', error: true);
      return;
    }
    final l = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_paso.php?paso=convenio',
      {'accion': 'activas'},
      'Buscando las empresas de convenio…',
    );
    if (l == null) return;
    final empresas = [
      for (final e in (l['empresas'] as List? ?? const []))
        if (e is Map) (codigo: _fmT(e['codigo']), nombre: _fmT(e['nombre'])),
    ];
    if (empresas.isEmpty) {
      _aviso(
        'No hay empresas de convenio activas. Se agregan en Liquidación de convenios › Empresas.',
        error: true,
      );
      return;
    }
    final total = doc.totales.total;
    final elegido = await _fmDialogoConvenio(
      _fmT(c['nombre']).isNotEmpty ? _fmT(c['nombre']) : cod,
      '${simboloMoneda(doc.moneda)}${fmt(total)}',
      empresas,
    );
    if (elegido == null) return;
    final g = await _fmEnviar('guardar');
    if (g == null) return;
    final numero = _fmT(g['numero']);
    final j = await _fmPost(
      '/apis/shared/venta/factusuper/cotizacion_paso.php?paso=convenio',
      {
        'accion': 'cargar',
        'numero': numero,
        'cliente': elegido.$1.codigo,
        'empleado': cod,
        'imprimir': elegido.$2,
      },
      'Cargando al convenio…',
    );
    if (j == null) {
      _aviso(
        'La cotización quedó guardada en el servidor (N.º ${numero.replaceFirst(RegExp(r'^0+'), '')}) pero no se cargó al convenio.',
        error: true,
      );
      return;
    }
    await _fmLimpiar();
    final noImprimio =
        j['impresion'] is Map && (j['impresion'] as Map)['ok'] != true;
    _aviso(
      'Cargado al convenio de ${elegido.$1.nombre}${noImprimio ? ', pero no se pudo imprimir' : ''}',
      error: noImprimio,
    );
  }

  /// MV-123: arriba el empleado y el total; la lista de empresas; «Imprimir comprobante» (por defecto SÍ: lleva la firma).
  /// → (empresa, imprimir), o null si canceló.
  Future<(({String codigo, String nombre}), bool)?> _fmDialogoConvenio(
    String empleado,
    String total,
    List<({String codigo, String nombre})> empresas,
  ) => showDialog<(({String codigo, String nombre}), bool)>(
    context: context,
    builder: (ctx) {
      var sel = empresas.length == 1 ? 0 : -1;
      var imprimir = true;
      const morado = Color(0xFF6E6390);
      return StatefulBuilder(
        builder: (ctx, poner) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.apartment_outlined, color: morado),
              SizedBox(width: 8),
              Expanded(child: Text('Cargar a convenio')),
              Text('MV-123', style: TextStyle(fontSize: 10, color: _Fm.suave)),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  empleado,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                Text(
                  'Total $total',
                  style: const TextStyle(color: _Fm.suave, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (var i = 0; i < empresas.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => poner(() => sel = i),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: i == sel
                                      ? morado
                                      : const Color(0xFFE5E7EB),
                                ),
                                color: i == sel
                                    ? morado.withValues(alpha: .12)
                                    : Colors.white,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    i == sel
                                        ? Icons.check_circle
                                        : Icons.apartment_outlined,
                                    size: 18,
                                    color: i == sel
                                        ? morado
                                        : const Color(0xFF9CA3AF),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      empresas[i].nombre,
                                      style: TextStyle(
                                        fontWeight: i == sel
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Imprimir comprobante'),
                  value: imprimir,
                  onChanged: (v) => poner(() => imprimir = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: morado),
              onPressed: sel < 0
                  ? null
                  : () => Navigator.pop(ctx, (empresas[sel], imprimir)),
              child: const Text('Procesar'),
            ),
          ],
        ),
      );
    },
  );

  /// MFM-CON: el empleado y «Imprimir» (por defecto NO, regla del dueño). → imprimir, o null si canceló.
  Future<bool?> _fmDialogoConsumo(String empleado) => showDialog<bool>(
    context: context,
    builder: (ctx) {
      var imprimir = false;
      return StatefulBuilder(
        builder: (ctx, poner) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.local_drink_outlined, color: Color(0xFF3B8B5A)),
              SizedBox(width: 8),
              Expanded(child: Text('Consumo de Personal')),
              Text('MFM-CON', style: TextStyle(fontSize: 10, color: _Fm.suave)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Se anota a la cuenta de:',
                style: TextStyle(color: _Fm.suave, fontSize: 13),
              ),
              const SizedBox(height: 4),
              Text(
                empleado,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Imprimir'),
                value: imprimir,
                onChanged: (v) => poner(() => imprimir = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, imprimir),
              child: const Text('Anotar'),
            ),
          ],
        ),
      );
    },
  );

  void _fmEspera(String texto) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 16),
            Expanded(child: Text(texto)),
          ],
        ),
      ),
    ),
  );

  /// MFM-PED: (imprimir original, copias) o null si canceló.
  Future<(bool, int)?> _fmDialogoPedido() => showDialog<(bool, int)>(
    context: context,
    builder: (ctx) {
      var original = _fmPedidoOriginal;
      var copias = _fmPedidoCopias.clamp(0, 4);
      return StatefulBuilder(
        builder: (ctx, poner) {
          final total = (original ? 1 : 0) + copias;
          final partes = [
            if (original) '1 original',
            if (copias > 0) '$copias ${copias == 1 ? 'copia' : 'copias'}',
          ];
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.send_and_archive_outlined, color: Color(0xFFF0A030)),
                SizedBox(width: 8),
                Expanded(child: Text('Enviar pedido')),
                Text(
                  'MFM-PED',
                  style: TextStyle(fontSize: 10, color: _Fm.suave),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                const SizedBox(height: 6),
                Text(
                  total > 0
                      ? 'Se imprime ${partes.join(' + ')} = $total tiquete${total == 1 ? '' : 's'}.'
                      : 'El pedido se envía SIN imprimir.',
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
                  _fmPedidoOriginal = original;
                  _fmPedidoCopias = copias;
                  Navigator.pop(ctx, (original, copias));
                },
                child: const Text('Enviar'),
              ),
            ],
          );
        },
      );
    },
  );
}
