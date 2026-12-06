/// MSE-009 «Solicitar autorización» (#3957, réplica de la web #4079). Cuando al cajero le falta un permiso de
/// autorización (crédito 314, descuento 023/006), en vez de la clave del supervisor elige de la lista a alguien que SÍ
/// lo tiene; a esa persona le llega un WhatsApp con el enlace (SE-010), y al tocar «Aprobar» la app sigue sola con
/// «Autorizado por (nombre)». Vence en 5 minutos y sirve una sola vez.
///
/// 🔑 La pieza es la de la web (apis/shared/venta/factusuper/autorizacion_paso.php → autorizaciones.php): misma tabla,
///    mismo mensaje, mismo enlace. Necesita internet (sin red el botón avisa y queda la clave del supervisor).
/// 🔑 La venta todavía no tiene número (se arma en el equipo): el documento es un rótulo («Venta nueva FactuMóvil»).
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../caja/cajeros.dart';
import '../datos/conexion.dart';
import 'dialogos.dart';
import 'tema.dart';

const rutaAutorizacion = '/apis/shared/venta/factusuper/autorizacion_paso.php';

/// Los permisos que se pueden solicitar (los mismos de la web).
const permisosSolicitables = {'314', '023', '006'};

/// Con qué llave y cajero se pide. Lo fija la caja al abrir (null = no se ofrece el botón).
class SolicitudRemota {
  final String llave, cajero, documento;
  const SolicitudRemota({
    required this.llave,
    required this.cajero,
    required this.documento,
  });
}

SolicitudRemota? solicitudRemota;

/// Cada cuánto se pregunta si ya respondió (la web: 3 s). Variable para las pruebas.
Duration sondeoAutorizacion = const Duration(seconds: 3);

const _que = {
  '314': 'dar crédito',
  '023': 'autorizar descuentos sobre el máximo',
  '006': 'autorizar ventas bajo la utilidad mínima',
};

/// Abre MSE-009. Devuelve el Cajero que aprobó (ya usada la autorización) o null.
Future<Cajero?> dialogoSolicitarAutorizacion(
  BuildContext context, {
  required Cajeros cajeros,
  required String permiso,
  required String detalle,
  SolicitudRemota? remota,
}) {
  final s = remota ?? solicitudRemota;
  if (s == null) return Future.value(null);
  return showDialog<Cajero>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Solicitar(
      cajeros: cajeros,
      permiso: permiso,
      detalle: detalle.length > 480 ? detalle.substring(0, 480) : detalle,
      remota: s,
    ),
  );
}

class _Solicitar extends StatefulWidget {
  final Cajeros cajeros;
  final String permiso, detalle;
  final SolicitudRemota remota;
  const _Solicitar({
    required this.cajeros,
    required this.permiso,
    required this.detalle,
    required this.remota,
  });
  @override
  State<_Solicitar> createState() => _EstadoSolicitar();
}

class _EstadoSolicitar extends State<_Solicitar> {
  late final Conexion con = Conexion(
    llave: widget.remota.llave,
    cajero: widget.remota.cajero,
  );
  List<Map<String, String>>? usuarios; // null = cargando
  String elegido = '';
  String error = '';
  bool enviando = false;
  int id = 0; // la solicitud enviada (0 = paso 1)
  String nombre = ''; // a quién se le pidió
  int segundos = 300;
  Timer? _reloj, _sondeo;
  bool _consultando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _parar();
    con.cerrar();
    super.dispose();
  }

  void _parar() {
    _reloj?.cancel();
    _sondeo?.cancel();
    _reloj = _sondeo = null;
  }

  Future<Map<String, dynamic>?> _pedir(
    String paso,
    Map<String, dynamic> cuerpo,
  ) async {
    try {
      return await con.post(
        '$rutaAutorizacion?paso=$paso',
        cuerpo,
        espera: const Duration(seconds: 15),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _cargar() async {
    final j = await _pedir('usuarios', {'permiso': widget.permiso});
    if (!mounted) return;
    setState(() {
      if (j == null) {
        usuarios = const [];
        error = 'Solicitar la autorización necesita internet.';
        return;
      }
      usuarios = [
        for (final u in (j['usuarios'] as List? ?? const []))
          if (u is Map)
            {
              'codigo': '${u['codigo'] ?? ''}'.trim(),
              'nombre': '${u['nombre'] ?? ''}'.trim(),
            },
      ];
      if (j['success'] != true) {
        error = '${j['error'] ?? 'No se pudo cargar la lista'}';
      } else if (usuarios!.isEmpty) {
        error = 'Nadie tiene este permiso para autorizar.';
      }
    });
  }

  Future<void> _enviar() async {
    if (elegido.isEmpty) {
      setState(() => error = 'Elija a quién le pide la autorización.');
      return;
    }
    setState(() {
      error = '';
      enviando = true;
    });
    final j = await _pedir('solicitar', {
      'permiso': widget.permiso,
      'documento': widget.remota.documento,
      'detalle': widget.detalle,
      'autoriza': elegido,
    });
    if (!mounted) return;
    if (j == null || j['success'] != true) {
      setState(() {
        enviando = false;
        error = j == null
            ? 'Sin conexión: no se pudo enviar la solicitud.'
            : '${j['error'] ?? 'No se pudo enviar la solicitud'}';
      });
      return;
    }
    setState(() {
      enviando = false;
      id = (j['id'] as num?)?.toInt() ?? 0;
      nombre = '${j['nombre'] ?? ''}';
      segundos = (((j['minutos'] as num?)?.toInt() ?? 5) * 60);
    });
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && segundos > 0) setState(() => segundos--);
    });
    _sondeo = Timer.periodic(sondeoAutorizacion, (_) => _consultar());
  }

  Future<void> _consultar() async {
    if (id == 0 || _consultando) return;
    _consultando = true;
    try {
      final j = await _pedir('estado', {'id': id});
      if (!mounted || j == null || j['success'] != true)
        return; // red: el próximo sondeo
      final estado = '${j['estado'] ?? ''}';
      if (estado == 'aprobada') {
        _parar();
        final u = await _pedir('usar', {
          'id': id,
          'permiso': widget.permiso,
          'documento': widget.remota.documento,
        });
        if (!mounted) return;
        if (u != null && u['success'] == true) {
          final cod = '${u['codigo'] ?? ''}'.trim();
          final nom = '${u['nombre'] ?? nombre}'.trim();
          Navigator.pop(
            context,
            widget.cajeros.buscar(cod) ?? Cajero(cod.isEmpty ? '?' : cod, nom),
          );
        } else {
          setState(
            () => error = u == null
                ? 'Se aprobó, pero se cortó la conexión al usarla. Solicítela de nuevo.'
                : '${u['error'] ?? 'No se pudo usar la autorización'}',
          );
        }
      } else if (estado == 'rechazada') {
        _parar();
        setState(
          () => error = '${j['nombre'] ?? nombre} rechazó la solicitud.',
        );
      } else if (estado == 'vencida' || estado == 'usada') {
        _parar();
        setState(() {
          error = 'La solicitud venció (pasaron 5 minutos sin respuesta). Puede pedirla de nuevo.';
          id = 0;
        });
      }
    } finally {
      _consultando = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final esperando = id != 0;
    final lista = usuarios;
    final reloj =
        '${segundos ~/ 60}:${(segundos % 60).toString().padLeft(2, '0')}';
    return AlertDialog(
      title: tituloDialogo(
        'Solicitar autorización',
        codigo: 'MSE-009 · ${widget.permiso}',
        icono: Icons.send_to_mobile_outlined,
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.detalle.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  widget.detalle,
                  style: const TextStyle(color: Color(0xFF9A3412)),
                ),
              ),
            const SizedBox(height: 14),
            if (!esperando) ...[
              if (lista == null)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (lista.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  key: const Key('mse009-usuario'),
                  initialValue: elegido.isEmpty ? null : elegido,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '¿A quién le pide la autorización?',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  items: [
                    for (final u in lista)
                      DropdownMenuItem(
                        value: u['codigo'],
                        child: Text(
                          '${u['nombre']} (${u['codigo']})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: enviando
                      ? null
                      : (v) => setState(() {
                          elegido = v ?? '';
                          error = '';
                        }),
                ),
                const SizedBox(height: 6),
                Text(
                  'Solo aparecen los ${lista.length} usuario(s) activos que pueden ${_que[widget.permiso] ?? 'autorizar esto'}. '
                  'Le llega un WhatsApp con el enlace para aprobar.',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ] else
              Column(
                children: [
                  const Icon(
                    Icons.mark_chat_read_outlined,
                    size: 40,
                    color: Color(0xFF16A34A),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Se le envió la solicitud a $nombre por WhatsApp.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Esperando la respuesta… apenas apruebe, la venta sigue sola.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    reloj,
                    key: const Key('mse009-reloj'),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Text(
                    'Vence a los 5 minutos',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error, style: const TextStyle(color: Marca.rojo)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        if (!esperando)
          FilledButton.icon(
            key: const Key('mse009-enviar'),
            onPressed: enviando || lista == null || lista.isEmpty
                ? null
                : _enviar,
            icon: const Icon(Icons.send),
            label: const Text('Enviar solicitud'),
          ),
      ],
    );
  }
}
