/// Diálogos de las OPCIONES de caja (#3957): fondo de caja (MV-112), registro de procesos (MV-113).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../caja/cierre.dart';
import '../caja/cola_procesos.dart';
import '../caja/clientes.dart';
import '../caja/datos_caja.dart';
import '../caja/estacion_config.dart';
import '../caja/documento.dart';
import '../caja/favoritos.dart';
import '../caja/fondo.dart';
import '../motor/redondeo.dart';
import 'cliente_fichas.dart';
import 'dialogos.dart';
import 'tema.dart';

/// MV-112 · Ingreso / retiro de fondo. `guardar` manda YA al servidor: si falla, la ventana queda abierta con el error
/// (para reintentar con el mismo monto); si sale bien, devuelve el resultado.
Future<ResultadoFondo?> dialogoFondo(
  BuildContext context,
  String tipo,
  Future<ResultadoFondo> Function(double monto, String detalle) guardar,
) {
  final t = tiposFondo[tipo]!;
  final monto = TextEditingController();
  final detalle = TextEditingController(text: t.detalle);
  final focoMonto = FocusNode();
  var error = '';
  var enviando = false;
  return showDialog<ResultadoFondo>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        Future<void> enviar() async {
          if (enviando) return;
          final m = leerMonto(monto.text);
          set(() {
            enviando = true;
            error = 'Registrando…';
          });
          final r = await guardar(m.isNaN ? 0 : m, detalle.text);
          if (!ctx.mounted) return;
          if (r.ok) return Navigator.pop(ctx, r);
          set(() {
            enviando = false;
            error = r.mensaje;
          });
          if (r.mensaje.contains('monto')) focoMonto.requestFocus();
        }

        return AlertDialog(
          title: tituloDialogo(
            t.titulo,
            codigo: 'MV-112',
            icono: tipo == 'FCA'
                ? Icons.move_to_inbox_outlined
                : Icons.outbox_outlined,
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: monto,
                  focusNode: focoMonto,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Monto',
                    prefixText: '₡ ',
                  ),
                  onSubmitted: (_) => enviar(),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: detalle,
                  decoration: const InputDecoration(labelText: 'Detalle'),
                  onSubmitted: (_) => enviar(),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Se registra en tiempo real: necesita internet. Sale el comprobante y se abre el cajón.',
                  style: TextStyle(color: Marca.tintaSuave, fontSize: 12.5),
                ),
                if (error.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    error,
                    style: TextStyle(
                      color: enviando ? Marca.azul : Marca.rojo,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: enviando ? null : () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              onPressed: enviando ? null : enviar,
              icon: const Icon(Icons.check),
              label: const Text('Guardar'),
            ),
          ],
        );
      },
    ),
  );
}

/// MV-113 · Cola de procesos (`pintarCola` de la web): lo que falta enviar EN ORDEN + lo enviado en 7 días, con el JSON
/// de envío de cada uno (ver / copiar), «Enviar ahora» y «Ventas del equipo».
Future<void> dialogoCola(
  BuildContext context, {
  required Future<List<FilaCola>> Function() cargar,
  required Future<String> Function() enviar,
  required VoidCallback verVentas,
}) => showDialog<void>(
  context: context,
  builder: (ctx) {
    List<FilaCola>? filas;
    FilaCola? elegida;
    var enviando = false;
    var cargando = false;
    String d2(int n) => n.toString().padLeft(2, '0');
    String hora(String t) {
      final f = DateTime.tryParse(t)?.toLocal();
      return f == null
          ? ''
          : '${d2(f.day)}/${d2(f.month)} ${d2(f.hour)}:${d2(f.minute)}:${d2(f.second)}';
    }

    return StatefulBuilder(
      builder: (ctx, set) {
        if (filas == null && !cargando) {
          cargando = true;
          cargar().then((f) {
            if (ctx.mounted) set(() => filas = f);
          });
        }
        final hay = filas?.any((f) => f.pendiente) ?? false;
        Widget estado(FilaCola f) {
          final ok = f.estado == 'procesado' || f.estado == 'procesada';
          final mal = f.estado.startsWith('rechazad');
          final err = f.estado == 'error';
          final c = ok
              ? Marca.verde
              : mal
              ? Marca.rojo
              : err
              ? Marca.ambar
              : Marca.azul;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              nombresEstado[f.estado] ?? f.estado,
              style: TextStyle(
                color: c,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        }

        return AlertDialog(
          title: tituloDialogo(
            'Cola de procesos',
            codigo: 'MV-113',
            icono: Icons.format_list_numbered,
          ),
          content: SizedBox(
            width: 900,
            height: 520,
            child: filas == null
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        resumenCola(filas!),
                        style: const TextStyle(color: Marca.tintaSuave),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: filas!.isEmpty
                            ? const Center(
                                child: Text(
                                  'Todavía no hay procesos en este equipo',
                                  style: TextStyle(color: Marca.tintaSuave),
                                ),
                              )
                            : ListView.separated(
                                itemCount: filas!.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (_, i) {
                                  final f = filas![i];
                                  return ListTile(
                                    dense: true,
                                    selected: identical(f, elegida),
                                    selectedTileColor: Marca.azulClaro,
                                    leading: SizedBox(
                                      width: 28,
                                      child: Text(
                                        f.pendiente ? '${f.orden}' : '',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    title: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text:
                                                '${nombresProceso[f.tipo] ?? f.tipo}  ',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          TextSpan(
                                            text: f.id,
                                            style: const TextStyle(
                                              color: Marca.tintaSuave,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    subtitle: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: [
                                              hora(f.fecha),
                                              if (f.detalle.isNotEmpty)
                                                f.detalle,
                                            ].join(' · '),
                                          ),
                                          if (f.error.isNotEmpty)
                                            TextSpan(
                                              text: '  ${f.error}',
                                              style: const TextStyle(
                                                color: Marca.rojo,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (f.monto != null)
                                          Text(
                                            '₡${fmt(f.monto!.toDouble())}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        const SizedBox(width: 12),
                                        estado(f),
                                        const SizedBox(width: 4),
                                        TextButton.icon(
                                          onPressed: f.json == null
                                              ? null
                                              : () => set(() => elegida = f),
                                          icon: const Icon(
                                            Icons.data_object,
                                            size: 16,
                                          ),
                                          label: const Text('ver'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                      if (elegida != null) ...[
                        const Divider(color: Marca.azul, thickness: 2),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'JSON de envío · ${nombresProceso[elegida!.tipo] ?? elegida!.tipo} · ${elegida!.id} · ${nombresEstado[elegida!.estado] ?? elegida!.estado}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(
                                    text: _jsonBonito(elegida!.json),
                                  ),
                                );
                                if (ctx.mounted) {
                                  ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
                                    const SnackBar(
                                      content: Text('JSON copiado'),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.copy, size: 16),
                              label: const Text('Copiar'),
                            ),
                            IconButton(
                              tooltip: 'Cerrar el JSON',
                              onPressed: () => set(() => elegida = null),
                              icon: const Icon(Icons.close, size: 18),
                            ),
                          ],
                        ),
                        Container(
                          height: 160,
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          color: Marca.fondo,
                          child: SingleChildScrollView(
                            child: SelectableText(
                              _jsonBonito(elegida!.json),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                verVentas();
              },
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Ventas del equipo'),
            ),
            FilledButton.icon(
              onPressed: enviando || !hay
                  ? null
                  : () async {
                      set(() => enviando = true);
                      final msg = await enviar();
                      final f = await cargar();
                      if (!ctx.mounted) return;
                      set(() {
                        enviando = false;
                        filas = f;
                        elegida = null;
                      });
                      if (msg.isNotEmpty) {
                        ScaffoldMessenger.maybeOf(ctx)
                            ?.showSnackBar(SnackBar(content: Text(msg)));
                      }
                    },
              icon: enviando
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.cloud_upload_outlined),
              label: const Text('Enviar ahora'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cerrar'),
            ),
          ],
        );
      },
    );
  },
);

String _jsonBonito(Object? j) => const JsonEncoder.withIndent('  ').convert(j);

/// MV-114 · Proformas de ESTE equipo. → ('abrir' | 'borrar', id) o null.
Future<(String, String)?> dialogoProformas(
  BuildContext context,
  List<Map<String, dynamic>> lista, {
  required bool puedeBorrar,
  String? actual,
}) {
  final l = [...lista]
    ..sort((a, b) => '${b['fecha']}'.compareTo('${a['fecha']}'));
  String hora(Object? t) {
    final d = DateTime.tryParse('$t')?.toLocal();
    if (d == null) return '';
    String x(int n) => n.toString().padLeft(2, '0');
    return '${x(d.day)}/${x(d.month)}/${d.year} ${x(d.hour)}:${x(d.minute)}';
  }

  // En pantalla angosta (celular) el total y el basurero dejaban el nombre en una columna de una letra (#3957, foto 12).
  final angosto = MediaQuery.sizeOf(context).width < 600;
  return showDialog<(String, String)>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: tituloDialogo(
        'Proformas de esta caja',
        codigo: 'MV-114',
        icono: Icons.folder_open_outlined,
      ),
      content: SizedBox(
        width: 760,
        height: 440,
        child: l.isEmpty
            ? const Center(
                child: Text(
                  'No hay proformas guardadas en este equipo',
                  style: TextStyle(color: Marca.tintaSuave),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${l.length} ${l.length == 1 ? 'proforma guardada' : 'proformas guardadas'} en esta caja',
                    style: const TextStyle(color: Marca.tintaSuave),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      itemCount: l.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final p = l[i];
                        final id = '${p['id']}';
                        final cli = (p['cliente'] as Map?) ?? const {};
                        final et = '${p['etiqueta'] ?? ''}';
                        return ListTile(
                          selected: actual == id,
                          onTap: () => Navigator.pop(ctx, ('abrir', id)),
                          leading: Icon(
                            p['cotizacion'] == true
                                ? Icons.description_outlined
                                : Icons.person_outline,
                            color: Marca.azul,
                          ),
                          title: Text.rich(
                            TextSpan(
                              children: [
                                if (p['cotizacion'] == true)
                                  const TextSpan(
                                    text: 'COTIZACIÓN  ',
                                    style: TextStyle(
                                      color: Marca.verde,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                TextSpan(text: '${cli['nombre'] ?? ''}'),
                                if (et.isNotEmpty)
                                  TextSpan(
                                    text: ' · $et',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          subtitle: Text(
                            '$id · ${hora(p['fecha'])} · ${p['lineas']} líneas${angosto ? ' · ₡${fmt((p['total'] as num?) ?? 0)}' : ''}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!angosto)
                                Text(
                                  '₡${fmt((p['total'] as num?) ?? 0)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                              if (!angosto) const SizedBox(width: 12),
                              Tooltip(
                                message: puedeBorrar
                                    ? 'Eliminar esta proforma del equipo'
                                    : 'Sin permiso para eliminar proformas (060)',
                                child: IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  color: Marca.rojo,
                                  onPressed: puedeBorrar
                                      ? () => Navigator.pop(ctx, ('borrar', id))
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cerrar'),
        ),
      ],
    ),
  );
}

/// MV-118 · FAVORITOS: panel lateral que se queda abierto para agregar varios (se oculta con «Ocultar», Esc o tocando
/// afuera). `agregar` suma 1 unidad; `cantidadEnVenta` dice cuánto ya va de ese artículo.
Future<void> panelFavoritos(
  BuildContext context, {
  required Favoritos favoritos,
  required Documento doc,
  required DatosCaja datos,
  required Future<void> Function(Map<String, dynamic> art) agregar,
  required void Function(String texto, {bool error}) aviso,
}) {
  var filas = <FilaFav>[];
  var mios = <String>[];
  var info = <String, dynamic>{};
  var campo = 'origen';
  var dir = 1;
  var cargado = false;
  final buscar = TextEditingController();
  var sugerencias = <Map<String, dynamic>>[];
  final ancho = MediaQuery.sizeOf(context).width;
  final w = ancho < 700 ? ancho * 0.85 : 440.0;

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Ocultar favoritos',
    barrierColor: Colors.black26,
    transitionDuration: const Duration(milliseconds: 220),
    transitionBuilder: (_, a, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
      child: child,
    ),
    pageBuilder: (ctx, _, _) => Align(
      alignment: Alignment.centerRight,
      child: Material(
        elevation: 12,
        child: SizedBox(
          width: w,
          height: double.infinity,
          child: StatefulBuilder(
            builder: (ctx, set) {
              Future<void> armar() async {
                final f = await favoritos.armar(doc);
                final m = await favoritos.delCajero(doc.cajero.usuario);
                final i = await favoritos.masVendidos();
                if (!ctx.mounted) return;
                set(() {
                  filas = f;
                  mios = m;
                  info = i;
                  cargado = true;
                });
              }

              if (!cargado) {
                cargado = true;
                armar().then((_) async {
                  if (await favoritos.refrescar(doc.cajero.usuario)) {
                    await armar();
                  }
                });
              }
              final enVenta = <String, double>{};
              for (final l in doc.lineas) {
                enVenta[l.codigo] = (enVenta[l.codigo] ?? 0) + l.cantidad;
              }
              Future<void> sumarMio(Map<String, dynamic> art) async {
                set(() => sugerencias = []);
                final ya = filas
                    .where((f) => f.codigo == '${art['codigo']}')
                    .firstOrNull;
                if (ya != null) {
                  aviso(
                    '«${art['nombre']}» ya está en la lista${ya.sistema ? ' (es de los más vendidos)' : ''}: no hace falta agregarlo',
                  );
                  buscar.clear();
                  return;
                }
                if (mios.length >= favMax) {
                  aviso(
                    'Son máximo $favMax favoritos propios: quite uno para agregar otro.',
                    error: true,
                  );
                  return;
                }
                await favoritos.guardarDelCajero(doc.cajero.usuario, [
                  ...mios,
                  '${art['codigo']}',
                ]);
                buscar.clear();
                await armar();
                aviso('«${art['nombre']}» quedó en sus favoritos');
              }

              Future<void> quitarMio(String codigo) async {
                await favoritos.guardarDelCajero(
                  doc.cajero.usuario,
                  mios.where((c) => c != codigo).toList(),
                );
                await armar();
              }

              Widget orden(String c, String t) {
                final activo = campo == c;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text('$t${activo ? (dir == 1 ? ' ▲' : ' ▼') : ''}'),
                    selected: activo,
                    onSelected: (_) => set(() {
                      if (activo) {
                        dir = -dir;
                      } else {
                        campo = c;
                        dir = 1;
                      }
                    }),
                  ),
                );
              }

              final lista = Favoritos.ordenar(filas, campo, dir);
              final fecha = DateTime.tryParse('${info['fecha']}')?.toLocal();
              String d2(int n) => n.toString().padLeft(2, '0');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    color: Marca.azul,
                    padding: const EdgeInsets.fromLTRB(20, 18, 8, 18),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: Color(0xFFFCD34D),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Favoritos',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Text(
                          'MV-118',
                          style: TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.chevron_right),
                          label: const Text('Ocultar'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          orden('origen', '★ Origen'),
                          orden('codigo', 'Código'),
                          orden('nombre', 'Nombre'),
                          orden('precio', 'Precio'),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: lista.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Todavía no hay favoritos en este equipo.\nLos más vendidos aparecen solos cuando hay ventas; los suyos se agregan abajo.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Marca.tintaSuave),
                            ),
                          )
                        : ListView.separated(
                            itemCount: lista.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final f = lista[i];
                              final n = enVenta[f.codigo] ?? 0;
                              return ListTile(
                                onTap: () async {
                                  await agregar(f.art);
                                  if (ctx.mounted) set(() {});
                                },
                                leading: SizedBox(
                                  width: 24,
                                  child: f.sistema
                                      ? Tooltip(
                                          message:
                                              'Más vendido n.º ${f.puesto}: lo eligió el sistema',
                                          child: const Icon(
                                            Icons.star_rounded,
                                            color: Marca.ambar,
                                          ),
                                        )
                                      : null,
                                ),
                                title: Text(
                                  f.nombre,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  '${f.codigo}${f.sistema && f.mio ? ' · también en sus favoritos' : ''}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (n > 0)
                                      Container(
                                        margin: const EdgeInsets.only(right: 8),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Marca.azulClaro,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          '× ${fmt(n, 3).replaceFirst(RegExp(r',?0+$'), '')}',
                                          style: const TextStyle(
                                            color: Marca.azul,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    f.sinPrecio
                                        ? const Text(
                                            'sin precio',
                                            style: TextStyle(color: Marca.rojo),
                                          )
                                        : Text(
                                            fmt(f.precio),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                    SizedBox(
                                      width: 40,
                                      child: f.mio
                                          ? IconButton(
                                              tooltip:
                                                  'Quitar de mis favoritos',
                                              icon: const Icon(
                                                Icons.close,
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  quitarMio(f.codigo),
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                    child: Text(
                      '★ = más vendidos de los últimos ${info['dias'] ?? 30} días'
                      '${fecha == null ? ' · todavía sin bajar (necesita internet una vez)' : ' · al ${d2(fecha.day)}/${d2(fecha.month)} ${d2(fecha.hour)}:${d2(fecha.minute)}'}\n'
                      'Sin estrella = sus favoritos (${mios.length} de $favMax), guardados en esta caja para ${doc.cajero.nombre}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Marca.tintaSuave,
                      ),
                    ),
                  ),
                  if (sugerencias.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final s in sugerencias)
                            ListTile(
                              dense: true,
                              title: Text('${s['nombre']}'),
                              subtitle: Text('${s['codigo']}'),
                              onTap: () => sumarMio(s),
                            ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                    child: TextField(
                      controller: buscar,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.add),
                        hintText: 'Agregar a mis favoritos: código o nombre…',
                      ),
                      onChanged: (t) => set(
                        () => sugerencias = t.trim().length < 2
                            ? []
                            : datos.buscar(t, limite: 8),
                      ),
                      onSubmitted: (t) {
                        final a = datos.articuloExacto(t.trim());
                        if (a != null) {
                          sumarMio(a);
                        } else if (sugerencias.length == 1) {
                          sumarMio(sugerencias.single);
                        }
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// MV-110 · Crear / editar cliente (también sin internet). `guardar` valida y guarda en el equipo; devuelve el error
/// ('' = listo) y la ventana se cierra con el cliente.
Future<Map<String, dynamic>?> dialogoClienteEditar(
  BuildContext context, {
  required String titulo,
  required String nota,
  required bool esNuevo,
  required bool conFactura,
  required Map<String, dynamic> original,
  required List<Map<String, dynamic>> monedas,
  required Future<(Map<String, dynamic>?, String)> Function(
    Map<String, dynamic> valores,
  )
  guardar,
  // MCL-001 móvil (#3957): pantalla completa, campos a lo ancho y «Más datos» plegado.
  bool movil = false,
  // Alta: consulta la cédula en el padrón de Hacienda (cedula_consultar.php) → nombre, tipo, actividades, domicilio.
  Future<Map<String, dynamic>> Function(String cedula)? consultarCedula,
  // Alta: el cliente que ya tiene esa cédula en el equipo (se avisa antes de guardar).
  Map<String, dynamic>? Function(String cedula)? existente,
  // #3957 (dueño 6-dic: «faltan partes»): con internet, el resto de MCL-001 como la web (Ubicación, Exonerar, Contrato,
  // Comisiones, Bitácora…). GET con la llave → JSON, o null sin red. Solo en el celular.
  Future<Map<String, dynamic>?> Function(String ruta, Map<String, String> q)?
  servidor,
  // #3957 (9-dic, «hacelos todos»): editar Exonerar, Comisiones por grupo, agregar a la Bitácora y el Link de pedido.
  Future<Map<String, dynamic>?> Function(
    String ruta,
    Map<String, dynamic> campos, {
    bool json,
  })?
  servidorPost,
  Map<String, String> agentes = const {},
}) {
  final ctl = <String, TextEditingController>{
    for (final k in camposCliente)
      if (k != 'tipo_cedula' && k != 'moneda')
        k: TextEditingController(text: '${original[k] ?? ''}'),
  };
  if (ctl['tipo_precio']!.text.isEmpty) ctl['tipo_precio']!.text = '1';
  var tipoCedula = '${original['tipo_cedula'] ?? ''}'.trim();
  if (tipoCedula.isEmpty) tipoCedula = '01';
  var moneda = '${original['moneda'] ?? ''}'.trim();
  if (moneda.isEmpty) moneda = 'CRC';
  final checks = {
    for (final k in checksCliente) k: '${original[k] ?? 0}' == '1',
  };
  var error = '';
  var guardando = false;
  // Consulta de la cédula (solo alta).
  var estadoCedula = '';
  var estadoOk = true;
  var consultando = false;
  var dirAuto = '';
  var actividades = <Map<String, dynamic>>[];
  const tipos = {
    '01': '01 - Cédula Física',
    '02': '02 - Cédula Jurídica',
    '03': '03 - DIMEX',
    '04': '04 - NITE',
    '05': '05 - Extranjero no domiciliado',
    '06': '06 - No contribuyente',
  };
  final listaMonedas = {
    for (final m in monedas)
      '${m['codigo']}': '${m['codigo']} · ${m['nombre']}',
    if (!monedas.any((m) => '${m['codigo']}' == moneda)) moneda: moneda,
  };

  // ── El resto de MCL-001 (#3957) ─────────────────────────────────────────────────────────────────────────────────
  // Se cargan del servidor (cliente_datos_obtener.php, el mismo de la web). `extraOrig` = cómo venían: al guardar
  // solo viaja lo que cambió, y el servidor arma el registro completo (factusuper_cliente.php).
  const textosExtra = [
    'fecha_nacimiento',
    'tipo_cliente',
    'zona',
    'interes',
    'dia_cobro',
    'monto_contrato',
    'detalle_contrato',
  ];
  for (final k in textosExtra) {
    ctl[k] = TextEditingController();
  }
  final sel = <String, String>{
    'agente': '',
    'tipo_comision': '',
    'provincia': '',
    'canton': '',
    'distrito': '',
    'barrio': '',
  };
  Map<String, String>? extraOrig;
  var extraEstado = servidor == null
      ? 'Estos datos se ven y se cambian con internet.'
      : 'Cargando del servidor…';
  final info = <String, String>{};
  var provincias = <(String, String)>[];
  var cantones = <(String, String)>[];
  var distritos = <(String, String)>[];
  var barrios = <(String, String)>[];
  var zonas = <String>[];
  var tiposCli = <String>[];
  var exoneraciones = <Map<String, dynamic>>[];
  var bitacora = <Map<String, dynamic>>[];
  // Fichas que se GUARDAN aparte, al momento (como la web): exoneraciones, comisiones, bitácora, link de pedido.
  final red = servidor != null && servidorPost != null
      ? ClienteRed(get: servidor, post: servidorPost)
      : null;
  var comisionesLista = <Map<String, dynamic>>[];
  var grupos = <(String, String)>[];
  var tiposBita = <String>[];
  var exoTipos = <(String, String)>[];
  var exoInst = <(String, String)>[];
  var puedeExo = false;
  var clienteId = '';
  var linkUrl = '';
  var waActivo = false;
  var linkAviso = '';
  var linkOcupado = false;
  final bitaEvento = TextEditingController();
  final bitaTipo = TextEditingController(text: 'GENERAL');
  void Function(void Function())? refrescar;
  void pintar(void Function() f) {
    final r = refrescar;
    if (r != null) {
      r(f);
    } else {
      f();
    }
  }

  String tx(Object? v) => '${v ?? ''}'.trim();
  String sinCero(Object? v) {
    final c = tx(v);
    return c == '00' || c == '0' ? '' : c;
  }

  String numero(Object? v) {
    final n = num.tryParse(tx(v));
    if (n == null) return tx(v);
    return n == n.roundToDouble() ? '${n.toInt()}' : '$n';
  }

  Map<String, String> extraAhora() => {
    for (final k in textosExtra) k: ctl[k]!.text.trim(),
    ...sel,
  };
  Future<Map<String, dynamic>?> pedir(
    String ruta, [
    Map<String, String> q = const {},
  ]) async {
    try {
      return await servidor!(ruta, q);
    } catch (_) {
      return null;
    }
  }

  Future<List<(String, String)>> terr(
    String archivo,
    String clave,
    Map<String, String> q,
  ) async {
    final j = await pedir('/apis/shared/territorio/$archivo', q);
    return [
      for (final x in (j?[clave] as List? ?? const []))
        if (x is Map) (tx(x['Cod']), tx(x['Nom'])),
    ];
  }

  Future<void> cargarCantones() async {
    final p = sel['provincia']!;
    final l = p.isEmpty
        ? <(String, String)>[]
        : await terr('cantones.php', 'cantones', {'provincia': p});
    pintar(() => cantones = l);
  }

  Future<void> cargarDistritos() async {
    final p = sel['provincia']!, c = sel['canton']!;
    final l = p.isEmpty || c.isEmpty
        ? <(String, String)>[]
        : await terr('distritos.php', 'distritos', {
            'provincia': p,
            'canton': c,
          });
    pintar(() => distritos = l);
  }

  Future<void> cargarBarrios() async {
    final p = sel['provincia']!, c = sel['canton']!, d = sel['distrito']!;
    final l = p.isEmpty || c.isEmpty || d.isEmpty
        ? <(String, String)>[]
        : await terr('barrios.php', 'barrios', {
            'provincia': p,
            'canton': c,
            'distrito': d,
          });
    pintar(() => barrios = l);
  }

  Future<void> cargarExoneraciones() async {
    final ex = await pedir(
      '/apis/shared/clientes/cliente_exoneracion_obtener.php',
      {'cliente_id': tx(original['codigo'])},
    );
    if (ex == null) return;
    pintar(
      () => exoneraciones = [
        for (final x in (ex['exoneraciones'] as List? ?? const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ],
    );
  }

  Future<void> cargarComisiones() async {
    final j = await pedir(
      '/apis/shared/clientes/cliente_comisiones_obtener.php',
      {'cliente_id': tx(original['codigo'])},
    );
    if (j == null) return;
    pintar(() {
      comisionesLista = [
        for (final x in (j['comisiones'] as List? ?? const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ];
      grupos = [
        for (final x in (j['grupos'] as List? ?? const []))
          if (x is Map) (tx(x['Cod']), tx(x['Nom'])),
      ];
    });
  }

  Future<void> cargarBitacora() async {
    final bi = await pedir(
      '/apis/shared/clientes/cliente_bitacora_obtener.php',
      {'cliente_id': tx(original['codigo'])},
    );
    if (bi == null) return;
    pintar(
      () => bitacora = [
        for (final x in (bi['registros'] as List? ?? const []))
          if (x is Map) Map<String, dynamic>.from(x),
      ],
    );
  }

  // Link de pedido (#2xxx de la web): se genera solo si el cliente no tiene; el contado (SN) no lleva.
  final generico = const {
    'SN',
    '0',
    '',
  }.contains(tx(original['codigo']).toUpperCase());
  Future<void> cargarLink() async {
    if (clienteId.isEmpty || red == null) return;
    Future<Map<String, dynamic>?> obtener() => pedir(
      '/apis/shared/clientes/cliente_token_pedido_obtener.php',
      {'cliente_id': clienteId},
    );
    var r = await obtener();
    if (r?['status'] == 'success' && r?['tiene_token'] != true && !generico) {
      await red.post('/apis/shared/clientes/cliente_token_pedido_generar.php', {
        'cliente_id': int.tryParse(clienteId) ?? 0,
      }, json: true);
      r = await obtener();
    }
    pintar(() {
      linkUrl = r?['status'] == 'success' ? tx(r?['url']) : '';
      waActivo = r?['wa_activo'] == true;
    });
  }

  // Cliente todavía PROVISIONAL (N-…, creado sin internet): el servidor no lo conoce. Se llena como un alta y lo que se
  // toque se suma a esa alta pendiente (Clientes.editar lo junta).
  final codigoCli = tx(original['codigo']);
  final conServidor = !esNuevo && !codigoCli.toUpperCase().startsWith('N-');
  Future<void> cargarExtras() async {
    final codigo = codigoCli;
    if (conServidor) {
      final j = await pedir('/apis/shared/clientes/cliente_datos_obtener.php', {
        'codigo': codigo,
      });
      final d = j?['data'];
      if (j == null || d is! Map) {
        pintar(
          () => extraEstado = j == null
              ? 'Sin internet: estos datos se ven y se cambian con conexión.'
              : 'No se pudieron cargar: ${tx(j['message'] ?? j['error'])}',
        );
        return;
      }
      pintar(() {
        info['codigo'] = tx(d['ClienteCodigo']);
        info['estado'] = tx(d['ClienteEstadoCodigo']) == '1'
            ? 'Activo'
            : 'Inactivo';
        final cre = tx(d['FechaCreado']);
        info['creado'] = cre.length >= 10 ? cre.substring(0, 10) : cre;
        final ult = tx(d['UltimaVenta']);
        info['ultima'] = ult.isEmpty
            ? 'Sin ventas'
            : (ult.length >= 10 ? ult.substring(0, 10) : ult);
        info['cuenta'] = tx(d['CuentaPrincipal']);
        clienteId = tx(d['Id']);
        info['telefonos'] = tx(d['Telefonos']);
        info['email'] = [
          d['EmailGeneral'],
          d['Email'],
          d['EmailFactura'],
        ].map(tx).firstWhere((e) => e.isNotEmpty, orElse: () => '');
        ctl['fecha_nacimiento']!.text = tx(d['FechaNacimiento']);
        ctl['tipo_cliente']!.text = tx(d['Tipo']);
        ctl['zona']!.text = tx(d['Zona']);
        ctl['interes']!.text = numero(d['PorcentajeInteres']);
        ctl['dia_cobro']!.text = tx(d['DiaCobro']);
        ctl['monto_contrato']!.text = numero(d['MontoContrato']);
        ctl['detalle_contrato']!.text = tx(d['DetalleContrato']);
        sel['agente'] = tx(d['AgenteVentaCodigo']);
        sel['tipo_comision'] = tx(d['TipoComision']);
        sel['provincia'] = sinCero(d['ProvinciaCodigo']);
        sel['canton'] = sinCero(d['CantonCodigo']);
        sel['distrito'] = sinCero(d['DistritoCodigo']);
        sel['barrio'] = sinCero(d['BarrioCodigo']);
      });
    }
    pintar(() {
      extraOrig = extraAhora();
      extraEstado = '';
    });
    final pv = await terr('provincias.php', 'provincias', {});
    pintar(() => provincias = pv);
    await cargarCantones();
    await cargarDistritos();
    await cargarBarrios();
    final z = await pedir('/apis/shared/clientes/cliente_zonas_listar.php');
    final t = await pedir('/apis/shared/clientes/cliente_tipos_listar.php');
    pintar(() {
      zonas = [
        for (final x in (z?['zonas'] as List? ?? const []))
          if (x is Map && tx(x['Nombre']).isNotEmpty) tx(x['Nombre']),
      ];
      tiposCli = [
        for (final x in (t?['tipos'] as List? ?? const []))
          if (x is Map && tx(x['Nombre']).isNotEmpty) tx(x['Nombre']),
      ];
    });
    if (conServidor) {
      final ex = await pedir(
        '/apis/shared/clientes/cliente_exoneracion_obtener.php',
        {'cliente_id': codigo},
      );
      final bi = await pedir(
        '/apis/shared/clientes/cliente_bitacora_obtener.php',
        {'cliente_id': codigo},
      );
      pintar(() {
        exoneraciones = [
          for (final x in (ex?['exoneraciones'] as List? ?? const []))
            if (x is Map) Map<String, dynamic>.from(x),
        ];
        bitacora = [
          for (final x in (bi?['registros'] as List? ?? const []))
            if (x is Map) Map<String, dynamic>.from(x),
        ];
        tiposBita = [for (final x in (bi?['tipos'] as List? ?? const [])) tx(x)]
            .where((x) => x.isNotEmpty)
            .toList();
      });
      await cargarComisiones();
      if (red != null) {
        final cat = await red.post(
          '/apis/shared/venta/factusuper/cliente_fichas_paso.php',
          const {},
          json: true,
        );
        List<(String, String)> par(Object? l) => [
          for (final x in (l as List? ?? const []))
            if (x is Map) (tx(x['Cod']), tx(x['Nom'])),
        ];
        pintar(() {
          exoTipos = par(cat?['tipos_exoneracion']);
          exoInst = par(cat?['instituciones']);
          puedeExo = cat?['puede_exonerar'] == true;
        });
        await cargarLink();
      }
    }
  }

  if (movil && servidor != null) cargarExtras();

  final abierto = showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        refrescar = set;
        Future<void> enviar() async {
          if (guardando) return;
          final v = <String, dynamic>{
            for (final e in ctl.entries) e.key: e.value.text,
            'tipo_cedula': tipoCedula,
            'moneda': moneda,
            for (final e in checks.entries) e.key: e.value ? 1 : 0,
          };
          for (final k in textosExtra) {
            v.remove(k);
          }
          final o = extraOrig;
          if (o != null) {
            final a = extraAhora();
            final fn = a['fecha_nacimiento']!;
            if (fn.isNotEmpty && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(fn)) {
              return set(
                () => error =
                    'Fecha de nacimiento: use aaaa-mm-dd (ej. 1990-05-31).',
              );
            }
            for (final k in ['interes', 'monto_contrato', 'dia_cobro']) {
              if (a[k]!.isNotEmpty && num.tryParse(a[k]!) == null) {
                return set(() => error = 'Revise el número en «$k».');
              }
            }
            for (final e in a.entries) {
              if (e.value != (o[e.key] ?? '')) v[e.key] = e.value;
            }
          }
          set(() => guardando = true);
          final (c, e) = await guardar(v);
          if (!ctx.mounted) return;
          if (e.isEmpty) return Navigator.pop(ctx, c ?? original);
          set(() {
            guardando = false;
            error = e;
          });
        }

        // Igual que verificarCedula() de MCL-001: el nombre solo se llena si está vacío; la dirección, si está vacía o
        // si la había puesto una consulta anterior; las actividades vienen en la misma respuesta.
        Future<void> consultar() async {
          if (consultarCedula == null || consultando) return;
          final ced = ctl['cedula']!.text.replaceAll(RegExp(r'\D'), '');
          if (ced.length < 9 || ced.length > 12) {
            return set(() {
              estadoCedula = 'Digite la cédula completa (9 a 12 números).';
              estadoOk = false;
            });
          }
          final ya = existente?.call(ced);
          set(() {
            consultando = true;
            estadoCedula = 'Consultando en Hacienda…';
            estadoOk = true;
          });
          final j = await consultarCedula(ced);
          if (!ctx.mounted) return;
          set(() {
            consultando = false;
            final nombre = '${j['nombre'] ?? ''}'.trim();
            if (j['success'] == true && nombre.isNotEmpty) {
              if (ctl['nombre']!.text.trim().isEmpty) {
                ctl['nombre']!.text = nombre;
              }
              final t = '${j['tipoIdentificacion'] ?? ''}'.trim();
              if (tipos.containsKey(t)) tipoCedula = t;
              final dom = j['domicilio'];
              if (dom is Map) {
                final texto = [dom['provincia'], dom['canton'], dom['distrito']]
                    .map((x) => '${x ?? ''}'.trim())
                    .where((x) => x.isNotEmpty)
                    .join(', ');
                final dir = ctl['direccion']!.text.trim();
                if (texto.isNotEmpty && (dir.isEmpty || dir == dirAuto)) {
                  ctl['direccion']!.text = texto;
                  dirAuto = texto;
                }
              }
              actividades = [
                for (final a in (j['actividades'] as List? ?? const []))
                  if (a is Map && '${a['codigo'] ?? ''}'.trim().isNotEmpty)
                    Map<String, dynamic>.from(a),
              ];
              if (actividades.isNotEmpty &&
                  !actividades.any(
                    (a) => '${a['codigo']}' == ctl['actividad']!.text.trim(),
                  )) {
                final pred =
                    actividades
                        .where((a) => a['predeterminada'] == true)
                        .firstOrNull ??
                    actividades.first;
                ctl['actividad']!.text = '${pred['codigo']}';
              }
              estadoCedula = '✓ $nombre';
              if (j['esContribuyente'] == false) {
                estadoCedula += ' · no está inscrito en Hacienda: regístrelo como no contribuyente';
              }
              estadoOk = true;
            } else {
              estadoCedula =
                  '⚠ ${'${j['error'] ?? ''}'.trim().isEmpty ? 'Sin datos en Hacienda: digite el nombre' : j['error']}';
              estadoOk = false;
            }
            if (ya != null) {
              estadoCedula +=
                  '\n⚠ Ya existe el cliente ${ya['codigo']} · ${ya['nombre']} con esa cédula: elíjalo en Clientes.';
              estadoOk = false;
            }
          });
        }

        String req(String t, {bool fe = false}) =>
            (fe ? conFactura : true) ? '$t *' : t;
        Widget campo(
          String k,
          String etiqueta, {
          double ancho = 260,
          String? ayuda,
          bool soloLectura = false,
          TextInputType? teclado,
          bool foco = false,
          Widget? sufijo,
          ValueChanged<String>? alEnviar,
        }) => SizedBox(
          width: movil ? double.infinity : ancho,
          child: TextField(
            controller: ctl[k],
            autofocus: foco,
            readOnly: soloLectura,
            keyboardType: teclado,
            decoration: InputDecoration(
              labelText: etiqueta,
              hintText: ayuda,
              filled: soloLectura ? true : null,
              suffixIcon: sufijo,
            ),
            onSubmitted: alEnviar ?? (_) => enviar(),
          ),
        );
        final conConsulta = esNuevo && consultarCedula != null;
        Widget tipoId() => SizedBox(
          width: movil ? double.infinity : 260,
          child: DropdownButtonFormField<String>(
            // La consulta puede cambiar el tipo: la llave lo redibuja.
            key: ValueKey('tipo-$tipoCedula'),
            initialValue: tipos.containsKey(tipoCedula) ? tipoCedula : '01',
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Tipo de identificación',
            ),
            items: [
              for (final e in tipos.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => tipoCedula = v ?? '01',
          ),
        );
        Widget cedula() => campo(
          'cedula',
          // Alta: siempre obligatoria. Edición: solo con factura electrónica.
          esNuevo ? 'Cédula / ID *' : req('Cédula / ID', fe: true),
          foco: esNuevo,
          teclado: movil ? TextInputType.number : null,
          sufijo: conConsulta
              ? (consultando
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        tooltip: 'Consultar en Hacienda',
                        icon: const Icon(Icons.travel_explore),
                        onPressed: consultar,
                      ))
              : null,
          alEnviar: conConsulta ? (_) => consultar() : null,
        );
        Widget avisoCedula() => SizedBox(
          width: movil ? double.infinity : 534,
          child: Text(
            estadoCedula,
            style: TextStyle(
              color: estadoOk ? Marca.verdeOscuro : Marca.ambar,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        // Actividades del padrón: se elige una con un toque (la web las guarda todas; la app manda la elegida, que
        // queda como predeterminada). Sin consulta (o sin internet) se digita el código a mano.
        Widget actividad() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            campo(
              'actividad',
              esNuevo
                  ? req('Actividad económica', fe: true)
                  : 'Actividad económica',
              ayuda: 'ej. 4711.0',
              soloLectura: !esNuevo,
            ),
            if (esNuevo && actividades.isNotEmpty)
              SizedBox(
                width: movil ? double.infinity : 534,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final a in actividades)
                      ChoiceChip(
                        label: Text(
                          '${a['codigo']} · ${a['nombre'] ?? ''}',
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected:
                            ctl['actividad']!.text.trim() == '${a['codigo']}',
                        onSelected: (_) => set(
                          () => ctl['actividad']!.text = '${a['codigo']}',
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );

        final selMoneda = SizedBox(
          width: movil ? double.infinity : 260,
          child: DropdownButtonFormField<String>(
            initialValue: moneda,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Moneda'),
            items: [
              for (final e in listaMonedas.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => moneda = v ?? 'CRC',
          ),
        );
        Widget marca(String k, String t) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: checks[k],
              onChanged: (v) => set(() => checks[k] = v ?? false),
            ),
            Text(t),
          ],
        );
        final marcas = Wrap(
          spacing: 20,
          children: [
            marca('exento', 'Exento de IVA'),
            marca('no_forzar_credito', 'No forzar crédito'),
          ],
        );
        // ── Fichas del resto de MCL-001 (#3957) ──
        final listo = extraOrig != null;
        Widget gris(String t) => Text(
          t,
          style: const TextStyle(color: Marca.tintaSuave, fontSize: 12.5),
        );
        Widget dato(String etq, String val) => Row(
          children: [
            Expanded(child: gris(etq)),
            Flexible(
              child: Text(
                val.isEmpty ? '—' : val,
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
        Widget lista(
          String k,
          String etiqueta,
          List<(String, String)> ops, {
          ValueChanged<String>? cambio,
          String ninguno = '(ninguno)',
        }) {
          final v = sel[k]!;
          final items = [
            ('', ninguno),
            ...ops,
            if (v.isNotEmpty && !ops.any((o) => o.$1 == v)) (v, v),
          ];
          return DropdownButtonFormField<String>(
            key: ValueKey('mcl001-$k-${ops.length}-$v'),
            initialValue: v,
            isExpanded: true,
            decoration: InputDecoration(labelText: etiqueta),
            items: [
              for (final o in items)
                DropdownMenuItem(
                  value: o.$1,
                  child: Text(o.$2, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: !listo
                ? null
                : (x) {
                    set(() => sel[k] = x ?? '');
                    cambio?.call(x ?? '');
                  },
          );
        }

        Widget sugerido(String k, String etiqueta, List<String> ops) => campo(
          k,
          etiqueta,
          soloLectura: !listo,
          sufijo: ops.isEmpty || !listo
              ? null
              : PopupMenuButton<String>(
                  tooltip: 'Elegir',
                  icon: const Icon(Icons.arrow_drop_down),
                  itemBuilder: (_) => [
                    for (final o in ops)
                      PopupMenuItem(value: o, child: Text(o)),
                  ],
                  onSelected: (o) => set(() => ctl[k]!.text = o),
                ),
        );
        List<Widget> conAviso(List<Widget> l) => [
          if (extraEstado.isNotEmpty) gris(extraEstado),
          ...l,
        ];
        // Link de pedido (web: cliente_token_pedido_* y cliente_link_pedido_enviar/estado). El cliente arma su pedido
        // desde ese link; se copia, se comparte o se le manda por WhatsApp/correo.
        Future<void> enviarLink(String canal) async {
          final destino = canal == 'whatsapp'
              ? primerTelefono(info['telefonos'] ?? '')
              : (info['email'] ?? '');
          set(() {
            linkOcupado = true;
            linkAviso = 'Enviando…';
          });
          final r = await red!.post(
            '/apis/shared/clientes/cliente_link_pedido_enviar.php',
            {
              'cliente_id': int.tryParse(clienteId) ?? 0,
              'canal': canal,
              'destino': destino,
            },
            json: true,
          );
          if (r == null || r['status'] != 'success') {
            return pintar(() {
              linkOcupado = false;
              linkAviso =
                  'NO se envió: ${r == null ? 'sin conexión' : tx(r['message'])}';
            });
          }
          if (r['modo'] == 'compartir') {
            pintar(() {
              linkOcupado = false;
              linkAviso =
                  'La empresa no tiene WhatsApp vinculado: compártalo usted al ${tx(r['telefono'])}.';
            });
            await SharePlus.instance.share(ShareParams(text: linkUrl));
            return;
          }
          if (r['modo'] != 'sistema') {
            return pintar(() {
              linkOcupado = false;
              linkAviso = '✓ Correo enviado a ${tx(r['email'])}.';
            });
          }
          pintar(
            () => linkAviso = 'Puesto en el WhatsApp de la empresa. Esperando la confirmación…',
          );
          final hasta = DateTime.now().add(const Duration(seconds: 45));
          while (DateTime.now().isBefore(hasta)) {
            await Future<void>.delayed(const Duration(milliseconds: 2500));
            final e = await pedir(
              '/apis/shared/clientes/cliente_link_pedido_estado.php',
              {'envio_id': tx(r['envio_id'])},
            );
            if (e?['estado'] == 'enviado') {
              return pintar(() {
                linkOcupado = false;
                linkAviso = '✓ WhatsApp ENVIADO al ${tx(r['telefono'])}.';
              });
            }
            if (e?['estado'] == 'error') {
              return pintar(() {
                linkOcupado = false;
                linkAviso =
                    'NO se pudo enviar el WhatsApp al ${tx(r['telefono'])}: ${tx(e!['error'])}';
              });
            }
          }
          pintar(() {
            linkOcupado = false;
            linkAviso = 'El mensaje quedó en cola y todavía NO ha salido. Suele tardar unos minutos.';
          });
        }

        Future<void> regenerarLink() async {
          if (linkUrl.isNotEmpty &&
              !await confirmar(
                ctx,
                'Regenerar link',
                '¿Regenerar el link? El link anterior dejará de funcionar.',
                'Regenerar',
              )) {
            return;
          }
          final id = {'cliente_id': int.tryParse(clienteId) ?? 0};
          if (linkUrl.isNotEmpty) {
            await red!.post(
              '/apis/shared/clientes/cliente_token_pedido_revocar.php',
              id,
              json: true,
            );
          }
          final r = await red!.post(
            '/apis/shared/clientes/cliente_token_pedido_generar.php',
            id,
            json: true,
          );
          pintar(() {
            if (r?['status'] == 'success' && tx(r?['url']).isNotEmpty) {
              linkUrl = tx(r!['url']);
              linkAviso = 'Link nuevo generado';
            } else {
              linkAviso = 'No se pudo generar el link';
            }
          });
        }

        Widget linkPedido() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Link de pedido',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SelectableText(
              linkUrl.isEmpty ? '(sin link)' : linkUrl,
              key: const Key('mcl001-link'),
              style: const TextStyle(fontSize: 12.5, color: Marca.azul),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  onPressed: linkUrl.isEmpty
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: linkUrl));
                          set(() => linkAviso = 'Link copiado');
                        },
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copiar'),
                ),
                OutlinedButton.icon(
                  onPressed: linkUrl.isEmpty
                      ? null
                      : () => SharePlus.instance.share(
                          ShareParams(text: linkUrl),
                        ),
                  icon: const Icon(Icons.share, size: 16),
                  label: const Text('Compartir'),
                ),
                OutlinedButton.icon(
                  onPressed: linkOcupado ? null : regenerarLink,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(linkUrl.isEmpty ? 'Generar' : 'Regenerar'),
                ),
                OutlinedButton.icon(
                  key: const Key('mcl001-link-wa'),
                  onPressed:
                      linkUrl.isEmpty ||
                          linkOcupado ||
                          primerTelefono(info['telefonos'] ?? '').isEmpty
                      ? null
                      : () => enviarLink('whatsapp'),
                  icon: const Icon(Icons.chat_outlined, size: 16),
                  label: Text(waActivo ? 'Enviar por WhatsApp' : 'WhatsApp'),
                ),
                OutlinedButton.icon(
                  onPressed:
                      linkUrl.isEmpty ||
                          linkOcupado ||
                          (info['email'] ?? '').isEmpty
                      ? null
                      : () => enviarLink('correo'),
                  icon: const Icon(Icons.mail_outline, size: 16),
                  label: const Text('Correo'),
                ),
              ],
            ),
            if (linkAviso.isNotEmpty) gris(linkAviso),
          ],
        );

        final esencialMas = <Widget>[
          if (conServidor)
            dato('Código', info['codigo'] ?? tx(original['codigo'])),
          campo(
            'fecha_nacimiento',
            'Fecha de nacimiento',
            ayuda: 'aaaa-mm-dd',
            soloLectura: !listo,
            sufijo: !listo
                ? null
                : IconButton(
                    tooltip: 'Calendario',
                    icon: const Icon(Icons.calendar_month_outlined),
                    onPressed: () async {
                      final hoy = DateTime.now();
                      final f = await showDatePicker(
                        context: ctx,
                        initialDate:
                            DateTime.tryParse(ctl['fecha_nacimiento']!.text) ??
                            DateTime(hoy.year - 30),
                        firstDate: DateTime(1900),
                        lastDate: hoy,
                      );
                      if (f != null) {
                        set(
                          () => ctl['fecha_nacimiento']!.text =
                              '${f.year}-${f.month.toString().padLeft(2, '0')}-${f.day.toString().padLeft(2, '0')}',
                        );
                      }
                    },
                  ),
          ),
          if (conServidor && listo && red != null && !generico) linkPedido(),
        ];
        final clasificacionMas = <Widget>[
          lista('agente', 'Agente de ventas', [
            for (final e in agentes.entries) (e.key, '${e.value} (${e.key})'),
          ], ninguno: 'Sin agente'),
          sugerido('tipo_cliente', 'Tipo de cliente', tiposCli),
          sugerido('zona', 'Zona', zonas),
          if (conServidor) ...[
            dato('Estado', info['estado'] ?? ''),
            dato('Fecha de creación', info['creado'] ?? ''),
            dato('Última venta', info['ultima'] ?? ''),
          ],
        ];
        final ubicacion = conAviso([
          lista(
            'provincia',
            'Provincia',
            provincias,
            cambio: (_) {
              set(() {
                sel['canton'] = sel['distrito'] = sel['barrio'] = '';
                cantones = distritos = barrios = [];
              });
              cargarCantones();
            },
          ),
          lista(
            'canton',
            'Cantón',
            cantones,
            cambio: (_) {
              set(() {
                sel['distrito'] = sel['barrio'] = '';
                distritos = barrios = [];
              });
              cargarDistritos();
            },
          ),
          lista(
            'distrito',
            'Distrito',
            distritos,
            cambio: (_) {
              set(() {
                sel['barrio'] = '';
                barrios = [];
              });
              cargarBarrios();
            },
          ),
          lista('barrio', 'Barrio', barrios),
        ]);
        final creditoMas = <Widget>[
          campo(
            'interes',
            '% Interés',
            soloLectura: !listo,
            teclado: TextInputType.number,
          ),
          campo(
            'dia_cobro',
            'Día de cobro',
            soloLectura: !listo,
            teclado: TextInputType.number,
          ),
          if (conServidor)
            dato(
              'Cuenta principal (CxC)',
              (info['cuenta'] ?? '').isEmpty
                  ? 'Su propia cuenta'
                  : info['cuenta']!,
            ),
        ];
        final enLinea = listo && red != null;
        Future<void> abrirExo(Map<String, dynamic>? x) async {
          if (!puedeExo) return;
          final cambio = await dialogoExoneracionCliente(
            ctx,
            red: red!,
            cliente: tx(original['codigo']),
            cedula: ctl['cedula']?.text.trim() ?? '',
            tipos: exoTipos,
            instituciones: exoInst,
            ex: x,
          );
          if (cambio) await cargarExoneraciones();
        }

        Future<void> borrarExo(Map<String, dynamic> x) async {
          final d = tx(x['ExDocumento']).isEmpty
              ? '(sin documento)'
              : tx(x['ExDocumento']);
          if (!await confirmar(
            ctx,
            'Eliminar exoneración',
            '¿Eliminar la exoneración $d de este cliente?',
            'Eliminar',
          )) {
            return;
          }
          final j = await red!.post(
            '/apis/shared/clientes/cliente_exoneracion_obtener.php',
            {
              'action': 'eliminar',
              'cliente_id': tx(original['codigo']),
              if (tx(x['Id']).isNotEmpty)
                'exoneracion_id': tx(x['Id'])
              else
                'ex_documento': tx(x['ExDocumento']),
            },
          );
          if (j?['success'] != true) {
            set(
              () => error = j == null
                  ? 'Sin conexión: no se eliminó la exoneración'
                  : tx(j['error']),
            );
            return;
          }
          await cargarExoneraciones();
        }

        final exonerar = conAviso([
          if (listo && !puedeExo)
            gris('Sin permiso 309: la ficha Exonerar se ve pero no se cambia.'),
          if (listo && exoneraciones.isEmpty) gris('Sin exoneraciones.'),
          for (final x in exoneraciones)
            Material(
              color: Colors.white,
              child: InkWell(
                key: Key('mcl001-exo-${tx(x['Id'])}'),
                onTap: enLinea && puedeExo ? () => abrirExo(x) : null,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    border: Border.all(color: Marca.borde),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${tx(x['ExDocumento']).isEmpty ? '(sin documento)' : tx(x['ExDocumento'])} · ${numero(x['ExPorcentajeExoneracion'])}%',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(tx(x['ExNombreInstitucion'])),
                            gris(
                              'Vence ${tx(x['FechaVencimiento']).split(' ').first} · '
                              '${tx(x['TotalCabys']).isEmpty ? 0 : tx(x['TotalCabys'])} CABYS'
                              '${tx(x['EsDefault']) == '1' ? ' · predeterminada' : ''}',
                            ),
                          ],
                        ),
                      ),
                      if (enLinea && puedeExo)
                        IconButton(
                          tooltip: 'Eliminar esta exoneración',
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Marca.rojo,
                          ),
                          onPressed: () => borrarExo(x),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (enLinea)
            Tooltip(
              message: puedeExo ? '' : 'Sin permiso 309',
              child: OutlinedButton.icon(
                key: const Key('mcl001-exo-nueva'),
                onPressed: puedeExo ? () => abrirExo(null) : null,
                icon: const Icon(Icons.add),
                label: const Text('Nueva exoneración'),
              ),
            ),
          if (enLinea && puedeExo && exoneraciones.isNotEmpty)
            gris('Toque una exoneración para cambiarla o ver sus CABYS.'),
        ]);
        final contrato = conAviso([
          campo(
            'monto_contrato',
            'Monto contrato',
            soloLectura: !listo,
            teclado: TextInputType.number,
          ),
          campo('detalle_contrato', 'Detalle de contrato', soloLectura: !listo),
        ]);
        Future<void> borrarComision(String g) async {
          if (!await confirmar(
            ctx,
            'Eliminar descuento',
            '¿Eliminar el descuento del grupo $g?',
            'Eliminar',
          )) {
            return;
          }
          final j = await red!.post(
            '/apis/shared/clientes/cliente_comisiones_guardar.php',
            {
              'action': 'eliminar',
              'cliente_id': tx(original['codigo']),
              'cod_grupo': g,
            },
          );
          if (j?['success'] != true) {
            set(
              () => error = j == null
                  ? 'Sin conexión: no se eliminó'
                  : tx(j['error']),
            );
            return;
          }
          await cargarComisiones();
        }

        final comisiones = conAviso([
          lista('tipo_comision', 'Tipo de comisión', const [
            ('R', 'R - Retenido'),
            ('E', 'E - Entregado'),
          ], ninguno: 'Sin comisión'),
          if (conServidor && listo) ...[
            const Text(
              'Descuento por grupo de artículo',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            if (comisionesLista.isEmpty) gris('Sin registros.'),
            for (final r in comisionesLista)
              Container(
                padding: const EdgeInsets.fromLTRB(8, 4, 0, 4),
                decoration: BoxDecoration(
                  border: Border.all(color: Marca.borde),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${tx(r['Cod_Grupo'])} · ${tx(r['GrupoNombre'])}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          gris(
                            '0-30 d: ${numero(r['d030'])}% · 30-60 d: ${numero(r['D3060'])}% · +60 d: ${numero(r['D60'])}%',
                          ),
                        ],
                      ),
                    ),
                    if (red != null)
                      IconButton(
                        tooltip: 'Eliminar',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Marca.rojo,
                        ),
                        onPressed: () => borrarComision(tx(r['Cod_Grupo'])),
                      ),
                  ],
                ),
              ),
            if (red != null)
              OutlinedButton.icon(
                key: const Key('mcl001-com-agregar'),
                onPressed: grupos.isEmpty
                    ? null
                    : () async {
                        if (await dialogoComisionCliente(
                          ctx,
                          red: red,
                          cliente: tx(original['codigo']),
                          grupos: grupos,
                        )) {
                          await cargarComisiones();
                        }
                      },
                icon: const Icon(Icons.add),
                label: const Text('Agregar descuento por grupo'),
              ),
          ],
        ]);
        Future<void> agregarBita() async {
          final ev = bitaEvento.text.trim();
          if (ev.isEmpty) return;
          final tipo = bitaTipo.text.trim().isEmpty
              ? 'GENERAL'
              : bitaTipo.text.trim();
          final j = await red!.post(
            '/apis/shared/clientes/cliente_bitacora_agregar.php',
            {'cliente_id': tx(original['codigo']), 'evento': ev, 'tipo': tipo},
          );
          if (j?['success'] != true) {
            set(
              () => error = j == null
                  ? 'Sin conexión: no se agregó a la bitácora'
                  : tx(j['error']),
            );
            return;
          }
          bitaEvento.clear();
          await cargarBitacora();
        }

        final bita = conAviso([
          if (listo && red != null) ...[
            TextField(
              key: const Key('mcl001-bita-evento'),
              controller: bitaEvento,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'Nuevo registro',
                hintText: 'Ej: Llamó para pedir estado de cuenta',
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('mcl001-bita-tipo'),
                    controller: bitaTipo,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'Tipo',
                      suffixIcon: tiposBita.isEmpty
                          ? null
                          : PopupMenuButton<String>(
                              tooltip: 'Elegir',
                              icon: const Icon(Icons.arrow_drop_down),
                              itemBuilder: (_) => [
                                for (final t in tiposBita)
                                  PopupMenuItem(value: t, child: Text(t)),
                              ],
                              onSelected: (t) => set(() => bitaTipo.text = t),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const Key('mcl001-bita-agregar'),
                  onPressed: agregarBita,
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar'),
                ),
              ],
            ),
          ],
          if (listo && bitacora.isEmpty) gris('Sin registros.'),
          for (final r in bitacora.take(40))
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                gris(
                  '${tx(r['Fecha']).length >= 16 ? tx(r['Fecha']).substring(0, 16) : tx(r['Fecha'])}'
                  ' · ${tx(r['UsuarioCodigo'])}'
                  '${tx(r['DetalleTipo']).isEmpty ? '' : ' · ${tx(r['DetalleTipo'])}'}',
                ),
                Text(tx(r['Evento'])),
              ],
            ),
        ]);
        // MCL-001 en el celular: FICHAS como la web (Esencial · Contacto · Clasificación · Crédito), dueño 6-dic:
        // «no salen sus fichas, los grupos». Cada una se pliega; Esencial abre abierta.
        Widget ficha(
          IconData ico,
          String titulo,
          List<Widget> hijos, {
          bool abierta = false,
          Color color = Marca.azul,
        }) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            border: Border.all(color: Marca.borde),
            borderRadius: BorderRadius.circular(6),
          ),
          clipBehavior: Clip.antiAlias,
          child: Theme(
            data: Theme.of(ctx).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: ValueKey('mcl001-$titulo'),
              initiallyExpanded: abierta,
              backgroundColor: Colors.white,
              collapsedBackgroundColor: const Color(0xFFF3F6FA),
              tilePadding: const EdgeInsets.symmetric(horizontal: 10),
              childrenPadding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
              leading: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(ico, color: Colors.white, size: 20),
              ),
              title: Text(
                titulo,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              children: [
                for (final w in hijos)
                  Padding(padding: const EdgeInsets.only(bottom: 12), child: w),
              ],
            ),
          ),
        );
        // Lo que se pide siempre (la pestaña «Esencial» de MCL-001).
        final principales = <Widget>[
          tipoId(),
          cedula(),
          if (estadoCedula.isNotEmpty) avisoCedula(),
          campo(
            'nombre',
            req('Nombre jurídico / Razón social'),
            ancho: 534,
            foco: !esNuevo && !movil, // celular: sin foco al abrir (si no, al elegir una lista la pantalla salta al nombre)
          ),
          campo(
            'comercial',
            'Nombre comercial',
            ancho: 534,
            ayuda: '(vacío = el nombre)',
          ),
          campo(
            'email_factura',
            req('Email facturación', fe: true),
            ancho: 534,
            ayuda: 'correo@ejemplo.com, otro@ejemplo.com',
            teclado: movil ? TextInputType.emailAddress : null,
          ),
          campo(
            'telefonos',
            'Teléfonos',
            teclado: movil ? TextInputType.phone : null,
          ),
          campo('direccion', 'Dirección', ancho: 534),
          actividad(),
        ];
        // Contacto, clasificación y crédito.
        final otros = <Widget>[
          campo('email_general', 'Email general', ancho: 260),
          campo('email_cobro', 'Email estado de cuenta', ancho: 260),
          campo('contacto', 'Contacto'),
          campo(
            'tipo_precio',
            'Tipo de precio (1-10)',
            ancho: 170,
            teclado: TextInputType.number,
          ),
          campo(
            'descuento',
            'Descuento %',
            ancho: 170,
            teclado: TextInputType.number,
          ),
          selMoneda,
          campo(
            'monto_credito',
            'Monto de crédito',
            ancho: 170,
            teclado: TextInputType.number,
          ),
          campo(
            'plazo',
            'Plazo (días)',
            ancho: 170,
            teclado: TextInputType.number,
          ),
        ];

        final cabeza = tituloDialogo(
          titulo,
          codigo: movil ? 'MCL-001' : 'MV-110',
          icono: esNuevo
              ? Icons.person_add_alt_1_outlined
              : Icons.manage_accounts_outlined,
        );
        final cuerpo = SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(nota, style: const TextStyle(color: Marca.tintaSuave)),
              const SizedBox(height: 14),
              if (movil) ...[
                // Como la web: Esencial SIEMPRE abierta; las demás cerradas, se abren al tocarlas (dueño 6-dic).
                ficha(
                  Icons.person_outline,
                  'Esencial',
                  [...principales, ...esencialMas],
                  abierta: true,
                  color: const Color(0xFF3B82F6),
                ),
                ficha(
                  Icons.phone_outlined,
                  'Contacto',
                  otros.sublist(0, 3),
                  color: const Color(0xFF14B8A6),
                ),
                ficha(Icons.sell_outlined, 'Clasificación', [
                  ...otros.sublist(3, 6),
                  ...clasificacionMas,
                  marca('exento', 'Exento de IVA'),
                ], color: const Color(0xFF8B5CF6)),
                ficha(
                  Icons.location_on_outlined,
                  'Ubicación',
                  ubicacion,
                  color: const Color(0xFF0D9488),
                ),
                ficha(Icons.credit_card, 'Crédito', [
                  ...otros.sublist(6),
                  ...creditoMas,
                  marca('no_forzar_credito', 'No forzar crédito'),
                ], color: const Color(0xFFF59E0B)),
                if (conServidor)
                  ficha(
                    Icons.verified_user_outlined,
                    'Exonerar',
                    exonerar,
                    color: const Color(0xFF22C55E),
                  ),
                ficha(
                  Icons.description_outlined,
                  'Contrato',
                  contrato,
                  color: const Color(0xFF64748B),
                ),
                ficha(
                  Icons.percent,
                  'Comisiones',
                  comisiones,
                  color: const Color(0xFFEC4899),
                ),
                if (conServidor)
                  ficha(
                    Icons.menu_book_outlined,
                    'Bitácora',
                    bita,
                    color: const Color(0xFF6366F1),
                  ),
              ] else ...[
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [...principales, ...otros],
                ),
                const SizedBox(height: 8),
                marcas,
              ],
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error,
                    style: const TextStyle(
                      color: Marca.rojo,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        );
        final cancelar = guardando ? null : () => Navigator.pop(ctx);
        final etiqueta = Text(esNuevo ? 'Crear cliente' : 'Guardar');

        // MCL-001 en el celular: PANTALLA COMPLETA (dueño, 6-dic: con el teclado abierto la ventana quedaba chica).
        // Los botones van fijos abajo y suben con el teclado; los campos se desplazan en el medio.
        if (movil) {
          return Dialog.fullscreen(
            child: Scaffold(
              backgroundColor: Colors.white,
              body: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Encabezado azul con la X, como la web.
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                      color: Marca.azul,
                      child: Row(
                        children: [
                          Icon(
                            esNuevo ? Icons.person_add_alt_1 : Icons.person,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              titulo,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x33FFFFFF),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'MCL-001',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                              ),
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Cerrar',
                            onPressed: cancelar,
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: cuerpo,
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const Key('mcl001-cancelar'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                              ),
                              onPressed: cancelar,
                              child: const Text('Cancelar'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              key: const Key('mcl001-guardar'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                              ),
                              onPressed: guardando ? null : enviar,
                              icon: const Icon(Icons.check),
                              label: etiqueta,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 40,
            vertical: 24,
          ),
          title: cabeza,
          content: SizedBox(width: 820, child: cuerpo),
          actions: [
            TextButton(onPressed: cancelar, child: const Text('Cancelar')),
            FilledButton.icon(
              onPressed: guardando ? null : enviar,
              icon: const Icon(Icons.check),
              label: etiqueta,
            ),
          ],
        );
      },
    ),
  );
  abierto.whenComplete(() {
    refrescar = null;
    // Con demora: la ventana todavía anima al cerrarse.
    Future<void>.delayed(const Duration(seconds: 1), () {
      bitaEvento.dispose();
      bitaTipo.dispose();
    });
  });
  return abierto;
}

/// MV-106 · Exoneración (igual que FactuDesk) sobre [indices]. → 'aplicar' / 'quitar' con el plan, o null.
Future<(String, Map<String, dynamic>?)?> dialogoExoneracion(
  BuildContext context, {
  required Documento doc,
  required List<int> indices,
  required bool todas,

  /// 'todo' = la ventana de FactuDesk (Quitar + Aplicar) · 'ver' = Vista previa (solo Cerrar) · 'aplicar' = sin Quitar
  /// (FactuMóvil separa las tres como la web, MV-OPC).
  String modo = 'todo',
}) {
  final angosto = MediaQuery.sizeOf(context).width < 600;
  final lista = doc.exoneracionesCliente();
  final mapa = doc.cabysExonerados();
  Map<String, dynamic>? elegida =
      lista.where((e) => e['vigente'] == true).firstOrNull ?? lista.firstOrNull;
  return showDialog<(String, Map<String, dynamic>?)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final plan = doc.exoneracionPlan(indices, elegida);
        final ok = plan.where((r) => r.exo != null).length;
        return AlertDialog(
          insetPadding: angosto
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 24)
              : null,
          title: tituloDialogo(
            modo == 'ver' ? 'Vista previa exoneración' : 'Exoneración',
            codigo: 'MV-106',
            icono: Icons.verified_user_outlined,
          ),
          content: SizedBox(
            width: 820,
            height: angosto ? 560 : 520,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text:
                            '${doc.cliente['codigo']} · ${doc.cliente['nombre']}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text: todas
                            ? ' — todas las líneas (no hay ninguna marcada)'
                            : ' — ${indices.length} líneas marcadas',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  mapa.isNotEmpty
                      ? 'El cliente tiene ${mapa.length} CABYS autorizados: a cada línea le toca la exoneración que cubre su CABYS.'
                      : 'El cliente no tiene CABYS registrados: la exoneración elegida cubre todas las líneas.',
                  style: const TextStyle(color: Marca.tintaSuave),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 170),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final e in lista)
                        RadioListTile<Map<String, dynamic>>(
                          dense: true,
                          value: e,
                          // ignore: deprecated_member_use
                          groupValue: elegida,
                          // ignore: deprecated_member_use
                          onChanged: mapa.isNotEmpty
                              ? null
                              : (v) => set(() => elegida = v),
                          title: Text(
                            '${'${e['documento'] ?? ''}'.isEmpty ? '(sin número)' : e['documento']} · tipo ${e['tipo_documento'] ?? '—'} · ${e['institucion'] ?? ''} · ${fmt((num.tryParse('${e['porcentaje']}') ?? 0))}%',
                            style: TextStyle(
                              color: e['vigente'] == true
                                  ? null
                                  : Marca.tintaSuave,
                            ),
                          ),
                          subtitle: Text(
                            '${e['vencimiento'] ?? ''}'.isEmpty
                                ? 'sin vencimiento'
                                : '${e['vigente'] == true ? 'vence' : 'VENCIDA'} ${e['vencimiento']}',
                            style: TextStyle(
                              color: e['vigente'] == true ? null : Marca.rojo,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView.separated(
                    itemCount: plan.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final r = plan[i];
                      final l = doc.lineas[r.indice];
                      return ListTile(
                        dense: true,
                        title: Text('${r.codigo} · ${r.nombre}'),
                        subtitle: angosto
                            ? Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text:
                                          'CABYS ${r.cabys.isEmpty ? '—' : r.cabys} · IVA ${fmt(l.tarifa, 0)}%\n',
                                    ),
                                    TextSpan(
                                      text: r.exo != null
                                          ? '✔ ${fmt(r.porcentaje)}% · doc ${r.exo!['documento']}'
                                          : '✖ ${r.motivo}',
                                      style: TextStyle(
                                        color: r.exo != null
                                            ? Marca.verde
                                            : Marca.rojo,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Text(
                                'CABYS ${r.cabys.isEmpty ? '—' : r.cabys} · IVA ${fmt(l.tarifa, 0)}%',
                              ),
                        trailing: angosto
                            ? null
                            : r.exo != null
                            ? Text(
                                '✔ ${fmt(r.porcentaje)}% · doc ${r.exo!['documento']}',
                                style: const TextStyle(
                                  color: Marca.verde,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : SizedBox(
                                width: 300,
                                child: Text(
                                  '✖ ${r.motivo}',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(color: Marca.rojo),
                                ),
                              ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(modo == 'ver' ? 'Cerrar' : 'Cancelar'),
            ),
            if (modo == 'todo')
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, ('quitar', null)),
                child: const Text('Quitar exoneración'),
              ),
            if (modo != 'ver')
              FilledButton.icon(
                onPressed: ok == 0
                    ? null
                    : () => Navigator.pop(ctx, ('aplicar', elegida)),
                icon: const Icon(Icons.verified_user_outlined),
                label: Text('Aplicar a $ok de ${plan.length}'),
              ),
          ],
        );
      },
    ),
  );
}

/// MU-001 · Cierre de caja (contador de monedas). [colaPendiente] = procesos sin enviar: se puede contar, pero no
/// contabilizar hasta enviarlos.
Future<String?> dialogoCierre(
  BuildContext context, {
  required CierreCaja cierre,
  required String nombreCajero,
  required double tipoCambio,
  required Future<int> Function() colaPendiente,
}) {
  final c = Conteo()..tipoCambio = tipoCambio > 0 ? tipoCambio : 500;
  final ctl = <String, TextEditingController>{};
  TextEditingController campo(String k, [String v = '']) =>
      ctl.putIfAbsent(k, () => TextEditingController(text: v));
  CierrePendiente? pend;
  var buscando = true, trabajando = false;
  var nota = '', error = '';
  var cola = 0;
  campo('tc', fmt(c.tipoCambio));
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        if (buscando && nota.isEmpty) {
          nota = 'Buscando el cierre pendiente…';
          () async {
            cola = await colaPendiente();
            final (p, e) = await cierre.pendiente();
            if (!ctx.mounted) return; // lo cerraron antes de que contestara
            set(() {
              buscando = false;
              pend = p;
              nota = e.isNotEmpty
                  ? e
                  : p == null
                  ? 'Modo solo conteo: no hay cierre pendiente. Contabilizar deshabilitado.'
                  : 'Cierre pendiente: asiento ${p.asiento}${p.nombre.isEmpty ? '' : ' · ${p.nombre}'}';
              if (cola > 0) {
                error =
                    'Hay $cola ${cola == 1 ? 'proceso' : 'procesos'} en la cola: puede contar, pero no contabilizar hasta enviarlos.';
              }
            });
          }();
        }
        double n(String t) {
          final v = leerMonto(t);
          return v.isNaN ? 0 : v;
        }

        void leer() {
          for (final d in c.denominaciones.keys.toList()) {
            c.denominaciones[d] = n(campo('d$d').text);
          }
          c
            ..tarjeta = n(campo('tarjeta').text)
            ..sinpe = n(campo('sinpe').text)
            ..transferencia = n(campo('transferencia').text)
            ..gastos = n(campo('gastos').text)
            ..dolares = n(campo('dolares').text)
            ..tipoCambio = n(campo('tc').text);
        }

        Widget fila(String k, String etiqueta, {double? valor}) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: valor == null ? 122 : 96,
                child: Text(
                  etiqueta,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(
                width: 96,
                child: TextField(
                  controller: campo(k),
                  textAlign: TextAlign.right,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '0',
                  ),
                  onChanged: (_) => set(leer),
                ),
              ),
              if (valor != null)
                Expanded(
                  child: Text(
                    '₡${fmt(valor * n(campo(k).text), 0)}',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: const TextStyle(
                      color: Marca.tintaSuave,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        );

        final dif = pend == null
            ? null
            : redondear(c.total - pend!.totalCaja, 2);
        final puedeContabilizar = pend != null && cola == 0 && !trabajando;
        Widget total(String t, double v, {Color? color, bool grande = false}) =>
            Row(
              children: [
                Expanded(child: Text(t)),
                Text(
                  '₡${fmt(v)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: grande ? 22 : 15,
                    color: color,
                  ),
                ),
              ],
            );
        return AlertDialog(
          title: tituloDialogo(
            'Cierre de caja',
            codigo: 'MU-001',
            icono: Icons.calculate_outlined,
          ),
          content: SizedBox(
            width: 860,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Cajero: $nombreCajero',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(nota, style: const TextStyle(color: Marca.tintaSuave)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 30,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: 260,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'MONEDAS',
                              style: TextStyle(
                                color: Marca.tintaSuave,
                                letterSpacing: 1.2,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 6),
                            for (final d in monedasCrc)
                              fila('d$d', '₡${fmt(d, 0)}', valor: d.toDouble()),
                            total('Subtotal', c.subMonedas),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 260,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'BILLETES',
                              style: TextStyle(
                                color: Marca.tintaSuave,
                                letterSpacing: 1.2,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 6),
                            for (final d in billetesCrc)
                              fila('d$d', '₡${fmt(d, 0)}', valor: d.toDouble()),
                            total('Subtotal', c.subBilletes),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 260,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'OTROS',
                              style: TextStyle(
                                color: Marca.tintaSuave,
                                letterSpacing: 1.2,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 6),
                            fila('tarjeta', 'Tarjeta'),
                            fila('sinpe', 'SINPE'),
                            fila('transferencia', 'Transferencia'),
                            fila('gastos', 'Gastos'),
                            fila('dolares', 'Dólares'),
                            fila('tc', 'Tipo cambio'),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 28),
                  total('Efectivo (monedas + billetes)', c.totalEfectivo),
                  const SizedBox(height: 6),
                  total(
                    'TOTAL CONTADO',
                    c.total,
                    grande: true,
                    color: Marca.azul,
                  ),
                  if (pend != null) ...[
                    const SizedBox(height: 6),
                    total('Según el sistema (control)', pend!.totalCaja),
                    total(
                      'Diferencia',
                      dif!,
                      color: dif.abs() < 0.01 ? Marca.verde : Marca.rojo,
                    ),
                  ],
                  if (error.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      error,
                      style: const TextStyle(
                        color: Marca.rojo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: trabajando ? null : () => Navigator.pop(ctx),
              child: const Text('Cerrar'),
            ),
            OutlinedButton.icon(
              onPressed: trabajando
                  ? null
                  : () async {
                      leer();
                      set(() => trabajando = true);
                      final e = await cierre.imprimir(c, nombreCajero, pend);
                      if (!ctx.mounted) return;
                      set(() {
                        trabajando = false;
                        error = e.isEmpty ? '' : 'No se imprimió: $e';
                        if (e.isEmpty)
                          nota =
                              'Conteo enviado a la impresora de comprobantes';
                      });
                    },
              icon: const Icon(Icons.print_outlined),
              label: const Text('Imprimir conteo'),
            ),
            Tooltip(
              message: pend == null
                  ? 'Requiere cierre de caja pendiente'
                  : cola > 0
                  ? 'Primero hay que enviar la cola (se necesita internet)'
                  : 'Contabilizar este cierre',
              child: FilledButton.icon(
                onPressed: !puedeContabilizar
                    ? null
                    : () async {
                        leer();
                        final d = redondear(c.total - pend!.totalCaja, 2);
                        if (d.abs() > 0.01 &&
                            !await confirmar(
                              ctx,
                              'Diferencia en el cierre',
                              'El cierre tiene una diferencia de ₡${fmt(d)}.\n\n¿Desea contabilizar de todos modos?',
                              'Contabilizar',
                            )) {
                          return;
                        }
                        // Justo antes: la cola tiene que seguir vacía.
                        final n = await colaPendiente();
                        if (n > 0) {
                          set(() {
                            cola = n;
                            error =
                                'No se puede contabilizar el cierre: hay $n procesos en la cola sin enviar.';
                          });
                          return;
                        }
                        set(() => trabajando = true);
                        final (ok, e) = await cierre.contabilizar(pend!, c);
                        if (!ctx.mounted) return;
                        if (e.isEmpty) return Navigator.pop(ctx, ok);
                        set(() {
                          trabajando = false;
                          error = e;
                        });
                      },
                icon: const Icon(Icons.task_alt),
                label: const Text('Contabilizar'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// CF-006 · Configuración de la estación (la del cajero): Ventas (factura, crédito, cotización, precio) · Cajas (caja,
/// comprobantes) · Inventario (bodega) — los grupos de estacion_form.js. Sin permiso todo se ve en gris con la razón.
/// → la configuración que quedó guardada (para refrescar la caja), o null.
Future<Map<String, dynamic>?> dialogoEstacion(
  BuildContext context,
  EstacionConfig ec,
) => showDialog<Map<String, dynamic>>(
  context: context,
  builder: (ctx) {
    DatosEstacion? d;
    String error = '';
    var cargando = false, guardando = false;
    final v = <String, String>{};
    final nums = <String, TextEditingController>{};
    return StatefulBuilder(
      builder: (ctx, set) {
        if (d == null && error.isEmpty && !cargando) {
          cargando = true;
          ec.cargar().then((r) {
            if (!ctx.mounted) return;
            set(() {
              d = r.$1;
              error = r.$2;
              if (d != null) {
                final f = d!.fila;
                for (final k in const ['BodegaCodigo', 'Caja', 'TipoPrecio']) {
                  v[k] = DatosEstacion.valorInicial(k, f[k]);
                }
                for (final i in impresorasEstacion) {
                  v[i.num] = DatosEstacion.valorInicial(i.num, f[i.num]);
                  nums[i.num] = TextEditingController(text: v[i.num]);
                  if (i.formato != null) {
                    v[i.formato!] = DatosEstacion.valorInicial(
                      i.formato!,
                      f[i.formato!],
                    );
                  }
                  v[i.ancho] = DatosEstacion.valorInicial(
                    i.ancho,
                    f[i.ancho],
                    anchoDef: i.anchoDef,
                  );
                  v[i.ruta] = DatosEstacion.valorInicial(i.ruta, f[i.ruta]);
                }
              }
            });
          });
        }
        final puede = d?.puedeGuardar ?? false;
        // #3957 (dueño, 18-dic: «usa toda la pantalla»): en el celular, pantalla completa y campos apilados.
        final angosto = MediaQuery.sizeOf(ctx).width < 600;

        // #3957 (dueño, 18-dic: «tomar en cuenta cómo se ve en la web»): el MISMO diseño que EstacionForm
        // (estacion_form.css): bandas Administrativo / Impresoras con su permiso, campos cuadrados, rótulo arriba.
        const azulEf = Color(0xFF1A4D80);
        const bandaEf = Color(0xFFE3EEFB);
        const rotuloEf = Color(0xFF5A7390);
        const bordeEf = Color(0xFFCDD9E8);
        final puedeAdm = d?.puedeAdministrativo ?? false;
        final puedeImp = d?.puedeImpresoras ?? false;

        InputDecoration deco() => const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.zero,
            borderSide: BorderSide(color: bordeEf, width: 1.5),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.zero,
            borderSide: BorderSide(color: bordeEf, width: 1.5),
          ),
        );

        Widget rotulo(String t, Widget campo) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Un solo renglón: con la letra grande del teléfono «N.º de impresora» se partía en dos y
            // desalineaba los campos de la fila (foto del dueño 18-dic) → se achica lo justo para caber.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                t,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: rotuloEf,
                ),
              ),
            ),
            const SizedBox(height: 4),
            campo,
          ],
        );

        Widget combo(String campo, String label, String queEs, bool habil) {
          final ops = d!.opciones(campo);
          final val = v[campo] ?? '';
          final aviso = d!.avisoFuera(campo, val, queEs);
          final hay = ops.any((o) => o.cod == val);
          return rotulo(
            label,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: hay
                      ? val
                      : (ops.isEmpty ? null : ops.first.cod),
                  isExpanded: true,
                  decoration: deco(),
                  items: [
                    for (final o in ops)
                      DropdownMenuItem(
                        value: o.cod,
                        child: Text(o.txt, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: habil
                      ? (x) => set(() => v[campo] = x ?? '')
                      : null,
                ),
                if (aviso != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '⚠ $aviso',
                      style: const TextStyle(color: Marca.ambar, fontSize: 12),
                    ),
                  ),
              ],
            ),
          );
        }

        Widget par(Widget a, Widget b) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: a),
            const SizedBox(width: 8),
            Expanded(child: b),
          ],
        );

        Widget banda(String nombre, String permiso, bool habil) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: const BoxDecoration(
            color: bandaEf,
            border: Border(left: BorderSide(color: azulEf, width: 3)),
          ),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                nombre.toUpperCase(),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F2F55),
                  letterSpacing: 0.3,
                ),
              ),
              Text(
                'Permiso $permiso',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: rotuloEf,
                ),
              ),
              if (!habil)
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock, size: 12, color: Color(0xFF8A5300)),
                    SizedBox(width: 3),
                    Text(
                      'Sin permiso: solo se ve',
                      style: TextStyle(fontSize: 12, color: Color(0xFF8A5300)),
                    ),
                  ],
                ),
            ],
          ),
        );

        Widget nota(String t) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1, right: 4),
                child: Icon(Icons.info_outline, size: 14, color: rotuloEf),
              ),
              Expanded(
                child: Text(
                  t,
                  style: const TextStyle(
                    fontSize: 12,
                    color: rotuloEf,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        );

        // La ruta solo a quien hoy imprime por Bluetooth (2) o Bridge (3): decisión del dueño, como la web.
        bool conRuta() =>
            impresorasEstacion.any((i) => v[i.ruta] == '2' || v[i.ruta] == '3');

        Widget impresora(ImpresoraEst i, bool ultima) {
          final ruta = v[i.ruta];
          final numero = rotulo(
            'N.º de impresora',
            TextField(
              controller: nums[i.num],
              enabled: puedeImp,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              decoration: deco(),
              onChanged: (x) => v[i.num] = x,
            ),
          );
          final ancho = combo(
            i.ancho,
            'Ancho',
            'El ancho de ${i.titulo}',
            puedeImp,
          );
          final formato = i.formato == null
              ? null
              : combo(
                  i.formato!,
                  'Formato',
                  'El formato de ${i.titulo}',
                  puedeImp,
                );
          final selRuta = ruta == '2' || ruta == '3'
              ? rotulo(
                  'Ruta',
                  DropdownButtonFormField<String>(
                    initialValue: ruta,
                    isExpanded: true,
                    decoration: deco(),
                    items: const [
                      DropdownMenuItem(value: '2', child: Text('Bluetooth')),
                      DropdownMenuItem(value: '3', child: Text('Bridge')),
                      DropdownMenuItem(value: '4', child: Text('WebSocket')),
                    ],
                    onChanged: puedeImp
                        ? (x) => set(() => v[i.ruta] = x!)
                        : null,
                  ),
                )
              : null;
          final doc = Text(
            i.titulo,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1E3A5F),
            ),
          );
          // Celular: el documento arriba, N.º + Ancho (+ Ruta) en una fila y el Formato a lo ancho debajo
          // (.ef-movil .ef-imp). Escritorio: un renglón por impresora, como la lista de la web.
          final cuerpoImp = angosto
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    doc,
                    const SizedBox(height: 8),
                    Row(
                      // por abajo: los campos quedan parejos aunque un rótulo se haya achicado
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(flex: 2, child: numero),
                        const SizedBox(width: 8),
                        Expanded(flex: 2, child: ancho),
                        if (selRuta != null) ...[
                          const SizedBox(width: 8),
                          Expanded(flex: 3, child: selRuta),
                        ],
                      ],
                    ),
                    if (formato != null) ...[
                      const SizedBox(height: 8),
                      formato,
                    ],
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 110,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: doc,
                      ),
                    ),
                    SizedBox(width: 110, child: numero),
                    const SizedBox(width: 8),
                    Expanded(child: formato ?? const SizedBox()),
                    const SizedBox(width: 8),
                    SizedBox(width: 90, child: ancho),
                    if (conRuta()) ...[
                      const SizedBox(width: 8),
                      SizedBox(width: 120, child: selRuta ?? const SizedBox()),
                    ],
                  ],
                );
          return Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: ultima
                ? null
                : const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFE3EBF5)),
                    ),
                  ),
            child: cuerpoImp,
          );
        }

        Widget cuerpo() {
          if (error.isNotEmpty && d == null) {
            return Center(
              child: Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Marca.rojo),
              ),
            );
          }
          if (d == null)
            return const Center(child: CircularProgressIndicator());
          final f = d!.fila;
          final usu = d!.usuarios;
          final det = '${f['Detalle'] ?? ''}'.trim();
          return ListView(
            children: [
              banda('Administrativo', d!.permisoAdministrativo, puedeAdm),
              if ('${f['EstacionNombre'] ?? ''}'.trim().isNotEmpty ||
                  det.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    [
                      '${f['EstacionNombre'] ?? ''}'.trim(),
                      det,
                    ].where((x) => x.isNotEmpty).join(' · '),
                    style: const TextStyle(color: rotuloEf, fontSize: 13),
                  ),
                ),
              combo('BodegaCodigo', 'Bodega', 'La bodega', puedeAdm),
              const SizedBox(height: 8),
              par(
                combo('Caja', 'Caja', 'La caja', puedeAdm),
                combo('TipoPrecio', 'Tipo de precio', 'El precio', puedeAdm),
              ),
              const SizedBox(height: 8),
              rotulo(
                'Usuarios que usan esta estación (${usu.length})',
                usu.isEmpty
                    ? const Text(
                        'Ningún usuario tiene asignada esta estación.',
                        style: TextStyle(color: rotuloEf, fontSize: 13),
                      )
                    : Column(
                        children: [
                          for (final u in usu)
                            Container(
                              margin: const EdgeInsets.only(bottom: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: const Color(0xFFDBE5F1),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.person, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${u['nom'] ?? ''}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '${u['cod'] ?? ''}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF7F9CBA),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
              nota(
                'El puesto, la oficina y el detalle se cambian en Configuración → Estaciones. '
                'Los usuarios se asignan ahí también.',
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 2, thickness: 2, color: bordeEf),
              ),
              banda('Impresoras', d!.permisoImpresoras, puedeImp),
              for (var k = 0; k < impresorasEstacion.length; k++)
                impresora(
                  impresorasEstacion[k],
                  k == impresorasEstacion.length - 1,
                ),
              if (conRuta())
                nota(
                  'La ruta solo sale en las impresoras que imprimen por Bluetooth o Bridge desde este equipo. '
                  'Si la pasa a WebSocket, ya no vuelve a aparecer.',
                ),
              const SizedBox(height: 12),
            ],
          );
        }

        final aviso = error.isNotEmpty && d != null
            ? Text(error, style: const TextStyle(color: Marca.rojo))
            : null;
        final guardar = Tooltip(
          message: d == null
              ? ''
              : puede
              ? 'Guardar en el servidor (necesita internet)'
              : 'Sin permiso (130, o 840 para la propia)',
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF22C55E),
              foregroundColor: Colors.white,
              shape: const RoundedRectangleBorder(),
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onPressed: d == null || !puede || guardando
                ? null
                : () async {
                    set(() {
                      guardando = true;
                      error = '';
                    });
                    // Los combos que muestran el primero de la lista porque lo guardado ya no está: se manda ese.
                    final valores = Map<String, String>.of(v);
                    for (final k in valores.keys.toList()) {
                      final ops = d!.opciones(k);
                      if (!k.endsWith('Num') &&
                          !k.endsWith('Ruta') &&
                          ops.isNotEmpty &&
                          !ops.any((o) => o.cod == valores[k])) {
                        valores[k] = ops.first.cod;
                      }
                    }
                    final (e, cfg) = await ec.guardar(valores);
                    if (!ctx.mounted) return;
                    if (e.isEmpty) {
                      Navigator.pop(ctx, cfg ?? const {});
                    } else {
                      set(() {
                        guardando = false;
                        error = e;
                      });
                    }
                  },
            icon: const Icon(Icons.check),
            label: Text(guardando ? 'Guardando…' : 'Guardar'),
          ),
        );

        if (angosto) {
          return Dialog.fullscreen(
            child: Scaffold(
              backgroundColor: Colors.white,
              body: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                      color: azulEf,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.settings_outlined,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Editar estación${d == null ? '' : ' #${d!.id}'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            color: const Color(0x33FFFFFF),
                            child: const Text(
                              'CF-006',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            key: const Key('cf006-cerrar'),
                            tooltip: 'Cerrar',
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: cuerpo(),
                      ),
                    ),
                    if (aviso != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: aviso,
                      ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                                backgroundColor: const Color(0xFFEEF4FB),
                                foregroundColor: const Color(0xFF4B5D73),
                                shape: const RoundedRectangleBorder(),
                                textStyle: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Cancelar'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: SizedBox(height: 50, child: guardar)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return AlertDialog(
          title: tituloDialogo(
            'Editar estación${d == null ? '' : ' #${d!.id}'}',
            codigo: 'CF-006',
            icono: Icons.settings_outlined,
          ),
          content: SizedBox(width: 680, height: 560, child: cuerpo()),
          actions: [
            if (aviso != null)
              Padding(padding: const EdgeInsets.only(right: 8), child: aviso),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            guardar,
          ],
        );
      },
    );
  },
);
