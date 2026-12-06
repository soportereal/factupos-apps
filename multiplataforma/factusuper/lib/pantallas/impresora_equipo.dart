// Impresora del equipo (#3957, dueño 4-dic-2026: la impresora Bluetooth «Por FactuPOS Print»). Réplica de
// Opciones › «Impresora Bluetooth» de FactuMóvil web (components/shared/impresion/movil_bluetooth), pero la impresora la
// maneja FactuPOS Print del mismo equipo (Bluetooth, BLE, SUNMI, USB, red): ahí se empareja y se le pone la COLA = el número
// de impresora de la estación. Esta pantalla dice si FactuPOS Print responde, qué impresoras de la estación tiene
// configuradas, imprime una PRUEBA y (Android) abre FactuPOS Print.
part of 'caja.dart';

const _canalPrint = MethodChannel('factusuper/print');

/// Lo que imprime cada papel de la estación (las claves de estacion.impresion).
const _papeles = {
  'contado': 'Facturas de contado',
  'credito': 'Facturas de crédito',
  'cotiza': 'Cotizaciones',
  'comprobante': 'Comprobantes (fondos, reportes)',
};

const _rutasImp = {2: 'Bluetooth', 3: 'Bridge', 4: 'Cola'};

extension _ImpresoraEquipo on _EstadoCaja {
  Future<void> _impresoraEquipo() async {
    _cerrarOpciones();
    await showDialog<void>(
      context: context,
      builder: (_) => _DialogoImpresora(
        empresa: widget.config.empresa,
        impresion: (widget.datos.estacion['impresion'] as Map?) ?? const {},
      ),
    );
    _foco();
  }
}

class _DialogoImpresora extends StatefulWidget {
  final String empresa;
  final Map impresion;
  const _DialogoImpresora({required this.empresa, required this.impresion});
  @override
  State<_DialogoImpresora> createState() => _EstadoImpresora();
}

class _EstadoImpresora extends State<_DialogoImpresora> {
  Map<String, dynamic>? _ping;
  bool _buscando = true;
  final _prueba =
      <String, String>{}; // cola → resultado de la prueba ('' = salió)

  @override
  void initState() {
    super.initState();
    _revisar();
  }

  Future<void> _revisar() async {
    setState(() => _buscando = true);
    final p = await pingPrint();
    if (!mounted) return;
    setState(() {
      _ping = p;
      _buscando = false;
    });
  }

  /// Las impresoras de la estación, sin repetir la cola (contado y crédito suelen ser la misma).
  List<(String, String, int, List<String>)> get _impresoras {
    final porCola = <String, (String, int, List<String>)>{};
    for (final e in _papeles.entries) {
      final cfg = widget.impresion[e.key];
      if (cfg is! Map) continue;
      final cola = colaNormal('${cfg['impresora'] ?? ''}');
      if (cola.isEmpty) continue;
      final ruta = int.tryParse('${cfg['ruta'] ?? ''}') ?? 4;
      final ya = porCola[cola];
      porCola[cola] = ya == null
          ? (cola, ruta, [e.value])
          : (cola, ya.$2, [...ya.$3, e.value]);
    }
    return [for (final x in porCola.values) (x.$1, '', x.$2, x.$3)];
  }

  Future<void> _probar(String cola) async {
    setState(() => _prueba[cola] = '…');
    final ahora = DateTime.now();
    String dos(int n) => n.toString().padLeft(2, '0');
    const lf = '\n', cen = '\x1B\x61\x01', izq = '\x1B\x61\x00';
    final texto =
        '$cen\x1B\x45\x01PRUEBA DE IMPRESION\x1B\x45\x00$lf'
        '${dos(ahora.day)}/${dos(ahora.month)}/${ahora.year} ${dos(ahora.hour)}:${dos(ahora.minute)}$lf$izq'
        'Empresa : ${widget.empresa}$lf'
        'Cola    : $cola$lf'
        '${sabor.nombre}$lf${lf * 4}\x1D\x56\x01';
    final e = await alPuerto(
      cola,
      widget.empresa,
      texto,
      'prueba-$cola-${ahora.millisecondsSinceEpoch}',
    );
    if (mounted) setState(() => _prueba[cola] = e);
  }

  Future<void> _abrirPrint() async {
    String r;
    try {
      r = '${await _canalPrint.invokeMethod<String>('abrir')}';
    } catch (_) {
      r = 'falta';
    }
    if (!mounted) return;
    if (r != 'ok') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'FactuPOS Print no está instalado en este equipo. Bájelo de soportereal.com/software (Android).',
          ),
          backgroundColor: Marca.rojo,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colas = _ping == null
        ? const <String, String>{}
        : colasDePrint(_ping!, widget.empresa);
    final imps = _impresoras;
    return AlertDialog(
      titlePadding: EdgeInsets.zero,
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      title: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        decoration: const BoxDecoration(
          color: Marca.azul,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Row(
          children: [
            const Icon(Icons.print_outlined, color: Colors.white),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Impresora',
                style: TextStyle(color: Colors.white, fontSize: 18),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ],
        ),
      ),
      content: SizedBox(
        width: 460,
        child: ListView(
          shrinkWrap: true,
          children: [
            _estado(),
            const SizedBox(height: 10),
            const Text(
              'Impresoras de la estación',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            if (imps.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('La estación no tiene impresoras configuradas.'),
              ),
            for (final (cola, _, ruta, papeles) in imps)
              _fila(cola, ruta, papeles, colas),
            const SizedBox(height: 10),
            const Text(
              'Para usar una impresora Bluetooth: en FactuPOS Print empareje la impresora y póngale como COLA el número que '
              'aparece arriba. La app le manda ahí las facturas, cotizaciones y comprobantes, con o sin internet.',
              style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _buscando ? null : _revisar,
          icon: const Icon(Icons.refresh),
          label: const Text('Revisar'),
        ),
        if (Platform.isAndroid)
          FilledButton.icon(
            key: const Key('imp-abrir-print'),
            onPressed: _abrirPrint,
            icon: const Icon(Icons.bluetooth),
            label: const Text('Abrir FactuPOS Print'),
          ),
      ],
    );
  }

  Widget _estado() {
    final (icono, color, texto) = _buscando
        ? (
            Icons.hourglass_top,
            const Color(0xFF64748B),
            'Buscando FactuPOS Print…',
          )
        : _ping == null
        ? (
            Icons.error_outline,
            Marca.rojo,
            'FactuPOS Print no responde en este equipo: ábralo (o instálelo) para poder imprimir.',
          )
        : (
            Icons.check_circle,
            Marca.verdeOscuro,
            'FactuPOS Print responde${_ping!['version'] != null ? ' (versión ${_ping!['version']})' : ''}.',
          );
    return Container(
      key: const Key('imp-estado'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icono, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(texto, style: TextStyle(color: color)),
          ),
        ],
      ),
    );
  }

  Widget _fila(
    String cola,
    int ruta,
    List<String> papeles,
    Map<String, String> colas,
  ) {
    final hay = colas.containsKey(cola);
    final nombre = colas[cola] ?? '';
    final prueba = _prueba[cola];
    final sub = [
      papeles.join(' · '),
      if (_ping != null)
        hay
            ? 'Configurada en FactuPOS Print${nombre.isNotEmpty ? ': $nombre' : ''}'
            : 'NO está configurada en FactuPOS Print de este equipo',
      if (prueba != null && prueba != '…')
        prueba.isEmpty ? 'Prueba enviada' : 'Prueba: $prueba',
    ].join('\n');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        isThreeLine: true,
        leading: Icon(
          ruta == 2 ? Icons.bluetooth : Icons.print,
          color: _ping == null
              ? const Color(0xFF94A3B8)
              : (hay ? Marca.verdeOscuro : Marca.ambar),
        ),
        title: Text(
          'Cola $cola · ${_rutasImp[ruta] ?? 'Ruta $ruta'}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(sub),
        trailing: OutlinedButton(
          key: Key('imp-probar-$cola'),
          onPressed: _ping == null || prueba == '…'
              ? null
              : () => _probar(cola),
          child: const Text('Prueba'),
        ),
      ),
    );
  }
}
