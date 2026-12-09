/// MCL-001 en la app — lo que faltaba de las fichas Exonerar, Comisiones, Bitácora y Link de pedido (#3957, dueño
/// 9-dic-2026: «hacelos todos»). Réplica de components/shared/clientes/cliente_editar/cliente_editar.js.
///
/// 🔑 Todo lo guardan los MISMOS archivos de la web en /apis/shared/clientes/ (la llave ya abre esa carpeta):
///    exoneración = cliente_exoneracion_obtener.php (POST action guardar|eliminar, permiso 309 en el servidor) ·
///    sus CABYS = cliente_exoneracion_cabys.php · consulta a Hacienda = /apis/shared/hacienda/exoneracion_consultar.php ·
///    comisiones = cliente_comisiones_guardar.php · bitácora = cliente_bitacora_agregar.php · link de pedido =
///    cliente_token_pedido_* + cliente_link_pedido_enviar/estado.php. Los catálogos de Exonerar (que la web pinta desde
///    PHP) los da apis/shared/venta/factusuper/cliente_fichas_paso.php.
/// 🔑 Necesita internet: son cambios del servidor, no van por la cola del equipo.
library;

import 'package:flutter/material.dart';

import 'dialogos.dart';
import 'tema.dart';

/// Pedidos al servidor con la llave (null = sin conexión).
class ClienteRed {
  final Future<Map<String, dynamic>?> Function(
    String ruta,
    Map<String, String> q,
  )
  get;

  /// POST: [json] = cuerpo JSON (si no, formulario como URLSearchParams de la web).
  final Future<Map<String, dynamic>?> Function(
    String ruta,
    Map<String, dynamic> campos, {
    bool json,
  })
  post;
  const ClienteRed({required this.get, required this.post});
}

const _rutaCli = '/apis/shared/clientes/';

String _tx(Object? v) => '${v ?? ''}'.trim();

/// Fecha del servidor (2026-12-09 o 2026-12-09 00:00) → DD/MM/YYYY (como `_fechaDDMMYYYY` de la web).
String fechaDDMMYYYY(Object? f) {
  final s = _tx(f);
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  return m == null ? s : '${m[3]}/${m[2]}/${m[1]}';
}

bool _fechaOk(String s) =>
    s.isEmpty || RegExp(r'^\d{2}/\d{2}/\d{4}$').hasMatch(s);

/// Formulario de UNA exoneración (nueva si [ex] es null). → true si se guardó o se cambiaron sus CABYS.
Future<bool> dialogoExoneracionCliente(
  BuildContext context, {
  required ClienteRed red,
  required String cliente,
  required String cedula,
  required List<(String, String)> tipos,
  required List<(String, String)> instituciones,
  Map<String, dynamic>? ex,
}) async {
  final c = <String, TextEditingController>{
    'doc': TextEditingController(text: _tx(ex?['ExDocumento'])),
    'pct': TextEditingController(
      text: _tx(ex?['ExPorcentajeExoneracion']).isEmpty
          ? ''
          : _tx(ex?['ExPorcentajeExoneracion']),
    ),
    'emi': TextEditingController(text: fechaDDMMYYYY(ex?['ExFechaEmision'])),
    'ven': TextEditingController(text: fechaDDMMYYYY(ex?['FechaVencimiento'])),
    'art': TextEditingController(text: _tx(ex?['Articulo'])),
    'inc': TextEditingController(text: _tx(ex?['Inciso'])),
    'cabys': TextEditingController(),
  };
  var tipo = _tx(ex?['ExTipoDocumento']);
  var inst = _tx(ex?['ExNombreInstitucionCodigo']);
  if (!tipos.any((t) => t.$1 == tipo)) tipo = '';
  if (!instituciones.any((t) => t.$1 == inst)) inst = '';
  var docGuardado = _tx(ex?['ExDocumento']);
  var exId = _tx(ex?['Id']);
  var cabys = <Map<String, dynamic>>[];
  var aviso = '';
  var avisoMal = false;
  var ocupado = false;
  var cambio = false;
  void Function(void Function())? refrescar;
  void pintar(void Function() f) => refrescar == null ? f() : refrescar!(f);

  Future<void> cargarCabys() async {
    if (docGuardado.isEmpty && exId.isEmpty) return;
    final j = await red.get('${_rutaCli}cliente_exoneracion_cabys.php', {
      'action': 'listar',
      'cliente_id': cliente,
      if (docGuardado.isNotEmpty) 'ex_documento': docGuardado,
    });
    pintar(
      () => cabys = [
        for (final x in (j?['cabys'] as List? ?? const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ],
    );
  }

  // Institución 03 (MAG): decreto 41824-H-MAG, 12 %, artículo 1, inciso 0 y fechas hoy / +2 años (solo lo vacío).
  void prellenarMAG() {
    if (inst != '03') return;
    if (tipo.isEmpty && tipos.any((t) => t.$1 == '03')) tipo = '03';
    void siVacio(String k, String v) {
      if (c[k]!.text.trim().isEmpty) c[k]!.text = v;
    }

    siVacio('doc', '41824-H-MAG');
    siVacio('art', '1');
    siVacio('inc', '0');
    if ((double.tryParse(c['pct']!.text.trim()) ?? 0) == 0)
      c['pct']!.text = '12';
    final h = DateTime.now();
    String f(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    siVacio('emi', f(h));
    siVacio('ven', f(DateTime(h.year + 2, h.month, h.day)));
  }

  Future<void> consultar(StateSetter set) async {
    final d = c['doc']!.text.trim();
    if (d.isEmpty) {
      return set(() {
        aviso = 'Escriba el número de documento';
        avisoMal = true;
      });
    }
    set(() {
      ocupado = true;
      aviso = 'Consultando Hacienda…';
      avisoMal = false;
    });
    final r = await red.get('/apis/shared/hacienda/exoneracion_consultar.php', {
      'autorizacion': d,
    });
    if (r == null || r['success'] != true) {
      return pintar(() {
        ocupado = false;
        aviso = r == null
            ? 'Sin conexión: no se pudo consultar'
            : (_tx(r['error']).isEmpty
                  ? 'No se pudo consultar'
                  : _tx(r['error']));
        avisoMal = true;
      });
    }
    final data = r['data'] is Map ? r['data'] as Map : const {};
    pintar(() {
      ocupado = false;
      final ced = _tx(data['identificacion']);
      if (cedula.isNotEmpty && ced.isNotEmpty && ced != cedula) {
        aviso = '⚠ La autorización es de otra cédula ($ced)';
        avisoMal = true;
      } else {
        aviso = 'Datos cargados desde Hacienda';
        avisoMal = false;
      }
      final td = data['tipoDocumento'];
      if (td is Map && tipos.any((t) => t.$1 == _tx(td['codigo'])))
        tipo = _tx(td['codigo']);
      final ci = _tx(data['CodigoInstitucion']);
      if (instituciones.any((t) => t.$1 == ci)) inst = ci;
      c['pct']!.text = _tx(data['porcentajeExoneracion']).isEmpty
          ? '100'
          : _tx(data['porcentajeExoneracion']);
      if (_tx(data['fechaEmision']).isNotEmpty)
        c['emi']!.text = fechaDDMMYYYY(data['fechaEmision']);
      if (_tx(data['fechaVencimiento']).isNotEmpty)
        c['ven']!.text = fechaDDMMYYYY(data['fechaVencimiento']);
    });
    final lista = [
      for (final x in (data['cabys'] as List? ?? const []))
        if (x is String)
          x
        else if (x is Map)
          _tx(x['codigo'] ?? x['Cabys'] ?? x['cabys']),
    ].where((x) => x.isNotEmpty).toList();
    if (lista.isEmpty || !context.mounted) return;
    if (docGuardado.isEmpty) {
      return pintar(
        () => aviso =
            'Hacienda trae ${lista.length} CABYS: guarde la exoneración y consulte de nuevo para importarlos.',
      );
    }
    final ok = await confirmar(
      context,
      'CABYS de Hacienda',
      'Hacienda trae ${lista.length} códigos CABYS. ¿Importarlos a este cliente? (reemplaza la lista actual de esta exoneración)',
      'Importar',
    );
    if (!ok) return;
    final j = await red.post('${_rutaCli}cliente_exoneracion_cabys.php', {
      'action': 'importar_lote',
      'cliente_id': cliente,
      'ex_documento': d,
      'cabys': lista,
    });
    pintar(() {
      if (j?['success'] == true) {
        cambio = true;
        aviso = 'CABYS importados: ${_tx(j!['nuevos'])}';
        avisoMal = false;
      } else {
        aviso = _tx(j?['error']).isEmpty
            ? 'No se pudieron importar los CABYS'
            : _tx(j!['error']);
        avisoMal = true;
      }
    });
    await cargarCabys();
  }

  Future<void> guardar(StateSetter set) async {
    if (tipo.isEmpty) {
      return set(() {
        aviso = 'Elija un tipo de documento';
        avisoMal = true;
      });
    }
    if (!_fechaOk(c['emi']!.text.trim()) || !_fechaOk(c['ven']!.text.trim())) {
      return set(() {
        aviso = 'Las fechas van como DD/MM/AAAA';
        avisoMal = true;
      });
    }
    set(() => ocupado = true);
    final instNom =
        instituciones.where((t) => t.$1 == inst).map((t) => t.$2).firstOrNull ??
        '';
    final j = await red.post('${_rutaCli}cliente_exoneracion_obtener.php', {
      'action': 'guardar',
      'cliente_id': cliente,
      if (exId.isEmpty) 'nueva': '1' else 'exoneracion_id': exId,
      'ExTipoDocumento': tipo,
      'ExDocumento': c['doc']!.text.trim(),
      'ExNombreInstitucionCodigo': inst,
      'ExNombreInstitucion': instNom,
      'ExPorcentajeExoneracion': c['pct']!.text.trim().isEmpty
          ? '0'
          : c['pct']!.text.trim(),
      'ExFechaEmision': c['emi']!.text.trim(),
      'FechaVencimiento': c['ven']!.text.trim(),
      'Articulo': c['art']!.text.trim(),
      'Inciso': c['inc']!.text.trim(),
    });
    pintar(() {
      ocupado = false;
      if (j?['success'] == true) {
        cambio = true;
        docGuardado = c['doc']!.text.trim();
        aviso = _tx(j!['mensaje']).isEmpty
            ? 'Exoneración guardada'
            : _tx(j['mensaje']);
        avisoMal = false;
      } else {
        aviso = j == null
            ? 'Sin conexión: no se guardó'
            : (_tx(j['error']).isEmpty
                  ? 'No se pudo guardar la exoneración'
                  : _tx(j['error']));
        avisoMal = true;
      }
    });
    if (j?['success'] == true) {
      // El alta no devuelve el Id: se busca para que el próximo «Guardar» la ACTUALICE y no cree otra.
      if (exId.isEmpty) {
        final l = await red.get('${_rutaCli}cliente_exoneracion_obtener.php', {
          'cliente_id': cliente,
        });
        final misma = [
          for (final x in (l?['exoneraciones'] as List? ?? const []))
            if (x is Map && _tx(x['ExDocumento']) == docGuardado) x,
        ];
        if (misma.isNotEmpty) exId = _tx(misma.last['Id']);
      }
      await cargarCabys();
    }
  }

  Future<void> cabysPoner(String accion, String codigo) async {
    if (codigo.isEmpty) return;
    final j = await red.post('${_rutaCli}cliente_exoneracion_cabys.php', {
      'action': accion,
      'cliente_id': cliente,
      'ex_documento': docGuardado,
      'cabys': codigo,
    });
    pintar(() {
      if (j?['success'] == true) {
        cambio = true;
        if (accion == 'agregar') c['cabys']!.clear();
      } else {
        aviso = _tx(j?['error']).isEmpty
            ? 'No se pudo cambiar el CABYS'
            : _tx(j!['error']);
        avisoMal = true;
      }
    });
    await cargarCabys();
  }

  cargarCabys();
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        refrescar = set;
        Widget campo(
          String k,
          String etiqueta, {
          TextInputType? teclado,
          String pista = '',
          int? max,
        }) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            key: Key('exo-$k'),
            controller: c[k],
            keyboardType: teclado,
            maxLength: max,
            decoration: InputDecoration(
              labelText: etiqueta,
              hintText: pista,
              counterText: '',
            ),
          ),
        );
        return Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
              title: Text(
                ex == null ? 'Nueva exoneración' : 'Exoneración',
                style: const TextStyle(fontSize: 17),
              ),
              leading: IconButton(
                key: const Key('exo-cerrar'),
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
            body: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('exo-tipo-$tipo'),
                  initialValue: tipo,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Tipo de documento',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Sin exoneración'),
                    ),
                    for (final t in tipos)
                      DropdownMenuItem(
                        value: t.$1,
                        child: Text(
                          '${t.$1} - ${t.$2}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => set(() => tipo = v ?? ''),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: campo(
                        'doc',
                        'Número de documento',
                        pista: 'Ej: AL-000123-2024',
                        max: 40,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: OutlinedButton.icon(
                        key: const Key('exo-consultar'),
                        onPressed: ocupado ? null : () => consultar(set),
                        icon: const Icon(
                          Icons.cloud_download_outlined,
                          size: 18,
                        ),
                        label: const Text('Hacienda'),
                      ),
                    ),
                  ],
                ),
                DropdownButtonFormField<String>(
                  key: ValueKey('exo-inst-$inst'),
                  initialValue: inst,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Institución'),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('-- Seleccione --'),
                    ),
                    for (final t in instituciones)
                      DropdownMenuItem(
                        value: t.$1,
                        child: Text(
                          '${t.$1} - ${t.$2}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => set(() {
                    inst = v ?? '';
                    prellenarMAG();
                  }),
                ),
                const SizedBox(height: 10),
                campo(
                  'pct',
                  '% exonerado',
                  teclado: TextInputType.number,
                  max: 3,
                ),
                Row(
                  children: [
                    Expanded(
                      child: campo(
                        'emi',
                        'Fecha emisión',
                        pista: 'DD/MM/AAAA',
                        max: 10,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: campo(
                        'ven',
                        'Vencimiento',
                        pista: 'DD/MM/AAAA',
                        max: 10,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(child: campo('art', 'Artículo', max: 10)),
                    const SizedBox(width: 8),
                    Expanded(child: campo('inc', 'Inciso', max: 10)),
                  ],
                ),
                if (aviso.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      aviso,
                      key: const Key('exo-aviso'),
                      style: TextStyle(
                        color: avisoMal ? Marca.rojo : const Color(0xFF047857),
                      ),
                    ),
                  ),
                FilledButton.icon(
                  key: const Key('exo-guardar'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: ocupado ? null : () => guardar(set),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Guardar exoneración'),
                ),
                const Divider(height: 28),
                Text(
                  'CABYS autorizados (${cabys.length})',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                if (docGuardado.isEmpty && exId.isEmpty)
                  const Text(
                    'Guarde primero la exoneración para agregarle CABYS.',
                    style: TextStyle(color: Marca.tintaSuave),
                  )
                else ...[
                  if (cabys.isEmpty)
                    const Text(
                      'Sin CABYS — la exoneración aplica a todas las líneas gravadas.',
                      style: TextStyle(color: Marca.tintaSuave),
                    ),
                  for (final x in cabys)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(_tx(x['Cabys'])),
                      subtitle: _tx(x['CabysNombre']) == _tx(x['Cabys'])
                          ? null
                          : Text(_tx(x['CabysNombre'])),
                      trailing: IconButton(
                        tooltip: 'Quitar',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Marca.rojo,
                        ),
                        onPressed: () =>
                            cabysPoner('eliminar', _tx(x['Cabys'])),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('exo-cabys'),
                          controller: c['cabys'],
                          keyboardType: TextInputType.number,
                          maxLength: 13,
                          decoration: const InputDecoration(
                            labelText: 'Agregar CABYS (13 dígitos)',
                            counterText: '',
                          ),
                        ),
                      ),
                      IconButton.filled(
                        onPressed: () =>
                            cabysPoner('agregar', c['cabys']!.text.trim()),
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
  refrescar = null;
  Future<void>.delayed(const Duration(seconds: 1), () {
    for (final x in c.values) {
      x.dispose();
    }
  });
  return cambio;
}

/// Descuento por grupo de artículo (ficha Comisiones de la web). → true si se agregó.
Future<bool> dialogoComisionCliente(
  BuildContext context, {
  required ClienteRed red,
  required String cliente,
  required List<(String, String)> grupos,
}) async {
  var grupo = '';
  final d = {
    'd030': TextEditingController(text: '0'),
    'd3060': TextEditingController(text: '0'),
    'd60': TextEditingController(text: '0'),
  };
  var error = '';
  var ocupado = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: tituloDialogo(
          'Descuento por grupo',
          codigo: 'MCL-001',
          icono: Icons.percent,
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: const Key('com-grupo'),
                isExpanded: true,
                initialValue: grupo.isEmpty ? null : grupo,
                decoration: const InputDecoration(
                  labelText: 'Grupo de artículo',
                ),
                items: [
                  for (final g in grupos)
                    DropdownMenuItem(
                      value: g.$1,
                      child: Text(
                        '${g.$1} · ${g.$2}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => set(() => grupo = v ?? ''),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final e in {
                    'd030': '0-30 días',
                    'd3060': '30-60 días',
                    'd60': '+60 días',
                  }.entries) ...[
                    if (e.key != 'd030') const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        key: Key('com-${e.key}'),
                        controller: d[e.key],
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: e.value,
                          suffixText: '%',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error, style: const TextStyle(color: Marca.rojo)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('com-agregar'),
            onPressed: ocupado
                ? null
                : () async {
                    if (grupo.isEmpty)
                      return set(() => error = 'Elija un grupo');
                    set(() => ocupado = true);
                    final j = await red.post(
                      '${_rutaCli}cliente_comisiones_guardar.php',
                      {
                        'action': 'agregar',
                        'cliente_id': cliente,
                        'cod_grupo': grupo,
                        for (final e in d.entries)
                          e.key: e.value.text.trim().isEmpty
                              ? '0'
                              : e.value.text.trim(),
                      },
                    );
                    if (!ctx.mounted) return;
                    if (j?['success'] == true) return Navigator.pop(ctx, true);
                    set(() {
                      ocupado = false;
                      error = j == null
                          ? 'Sin conexión: no se guardó'
                          : (_tx(j['error']).isEmpty
                                ? 'No se pudo guardar'
                                : _tx(j['error']));
                    });
                  },
            child: const Text('Agregar'),
          ),
        ],
      ),
    ),
  );
  Future<void>.delayed(const Duration(seconds: 1), () {
    for (final x in d.values) {
      x.dispose();
    }
  });
  return ok == true;
}

/// Primer teléfono que sirve para WhatsApp (celular de 8 dígitos; un fijo solo si no hay celular) — `_lpPrimerTelefono`.
String primerTelefono(String txt) {
  var respaldo = '';
  for (final p in txt.split(RegExp(r'[\/,;|\s]+'))) {
    var n = p.replaceAll(RegExp(r'\D'), '');
    if (n.isEmpty) continue;
    if (n.startsWith('00')) n = n.substring(2);
    if (n.length > 8) n = n.substring(n.length - 8);
    if (n.length != 8) continue;
    if (n[0] != '2') return n;
    if (respaldo.isEmpty) respaldo = n;
  }
  return respaldo;
}
