// FactuMóvil — Cotizaciones › «Servidor» y «Pedidos» (#3957 F3) = components/factumovil/cotizaciones de la web.
// Lista las cotizaciones guardadas en el SERVIDOR (las de otra caja o de la web) y los pedidos de los vendedores, y abre la
// elegida en la venta del equipo.
// Servidor: apis/shared/venta/factusuper/cotizaciones_servidor.php (portero) → los MISMOS archivos de la web:
//   listar = cotizaciones_listar (069 ver las de otros) · pedidos = pedido_listar · abrir = pedido_abrir (532, copia el pedido
//   en una proforma nueva) · obtener = cotizacion_datos_obtener.
// 🔑 Al abrirla, las líneas se arman con la copia del equipo y el TRATO de la cotización (nivel, precio y descuento, con las
//    reglas de siempre: 023/006). Al FACTURAR, el paquete lleva `cotizacionServidor` y el servidor la pasa a histórico con
//    el número de factura (como la web) → no queda viva y duplicada, y el pedido sale «Facturado».
part of 'caja.dart';

const _rutaCotServidor =
    '/apis/shared/venta/factusuper/cotizaciones_servidor.php';

class _CotServidor extends StatefulWidget {
  final String llave, cajero, filtro;
  final bool pedidos;
  final Map<String, String> vendedores;
  const _CotServidor({
    super.key,
    this.vendedores = const {},
    required this.llave,
    required this.cajero,
    required this.filtro,
    required this.pedidos,
  });
  @override
  State<_CotServidor> createState() => _EstadoCotServidor();
}

class _EstadoCotServidor extends State<_CotServidor> {
  bool _cargando = true, _todas = false, _puedeOtros = true, _puedeAbrir = true;
  String _error = '';
  DateTime? _desde,
      _hasta; // null = lo de siempre del servidor (últimos 3 meses)
  String _vendedor = ''; // '' = todos (con «Todas»)
  List<Map<String, dynamic>> _items = const [];
  Conexion? _con;
  Timer? _espera;
  int _pedido = 0;

  static String _t(Object? v) => '${v ?? ''}'.trim();
  static double _n(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
  static String _corto(Object? n) {
    final s = _t(n).replaceFirst(RegExp(r'^0+'), '');
    return s.isEmpty ? _t(n) : s;
  }

  static String _ymd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _elegirFechas() async {
    final n = DateTime.now();
    final hoy = DateTime(n.year, n.month, n.day);
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(n.year - 5),
      lastDate: hoy,
      initialDateRange: DateTimeRange(
        start: _desde ?? DateTime(hoy.year, hoy.month),
        end: _hasta ?? hoy,
      ),
      helpText: 'Desde / hasta',
      saveText: 'Aplicar',
    );
    if (r == null || !mounted) return;
    setState(() {
      _desde = r.start;
      _hasta = r.end;
    });
    _cargar();
  }

  /// Desde/Hasta y Vendedor (los filtros de la web).
  Widget _filtroFechasVendedor() {
    final vendedores = widget.vendedores.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final rango = _desde == null
        ? 'Desde / hasta: últimos 3 meses'
        : '${_fecha(_ymd(_desde!))} al ${_fecha(_ymd(_hasta!))}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('cot-fechas'),
                  onPressed: _elegirFechas,
                  icon: const Icon(Icons.date_range, size: 18),
                  label: Text(rango, overflow: TextOverflow.ellipsis),
                ),
              ),
              if (_desde != null)
                IconButton(
                  key: const Key('cot-fechas-quitar'),
                  tooltip: 'Quitar las fechas',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    setState(() => _desde = _hasta = null);
                    _cargar();
                  },
                ),
            ],
          ),
          if (!widget.pedidos && _todas && vendedores.isNotEmpty) ...[
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              key: ValueKey('cot-vendedor-$_vendedor'),
              initialValue: _vendedor,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Vendedor',
                prefixIcon: Icon(Icons.badge_outlined, size: 20),
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('Todos')),
                for (final e in vendedores)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text(
                      '${e.value} (${e.key})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) {
                setState(() => _vendedor = v ?? '');
                _cargar();
              },
            ),
          ],
        ],
      ),
    );
  }

  static String _fecha(Object? f) {
    final d = DateTime.tryParse(_t(f).replaceFirst(' ', 'T'));
    if (d == null) return '';
    String x(int n) => n.toString().padLeft(2, '0');
    return '${x(d.day)}/${x(d.month)}/${d.year}';
  }

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant _CotServidor old) {
    super.didUpdateWidget(old);
    if (old.filtro != widget.filtro) {
      _espera?.cancel();
      _espera = Timer(const Duration(milliseconds: 400), _cargar);
    }
  }

  @override
  void dispose() {
    _espera?.cancel();
    _con?.cerrar();
    super.dispose();
  }

  Future<void> _cargar() async {
    final yo = ++_pedido;
    setState(() {
      _cargando = true;
      _error = '';
    });
    try {
      final con = _con ??= Conexion(llave: widget.llave, cajero: widget.cajero);
      final j = await con.post(
        '$_rutaCotServidor?paso=${widget.pedidos ? 'pedidos' : 'listar'}',
        {
          'q': widget.filtro,
          if (!widget.pedidos) 'usuario': _todas ? _vendedor : widget.cajero,
          if (_desde != null) 'desde': _ymd(_desde!),
          if (_hasta != null) 'hasta': _ymd(_hasta!),
        },
        espera: const Duration(seconds: 20),
      );
      if (!mounted || yo != _pedido) return;
      setState(() {
        _cargando = false;
        if (j['success'] != true) {
          _error = _t(j['error']).isEmpty
              ? 'No se pudo consultar el servidor'
              : _t(j['error']);
          return;
        }
        if (j['sin_migracion'] == true) {
          _error = 'El flujo de pedidos aún no está habilitado en esta empresa';
          return;
        }
        if (widget.pedidos) {
          _puedeAbrir = j['puede_abrir'] == true;
        } else {
          _puedeOtros = j['puede_ver_otros'] == true;
          if (!_puedeOtros) _todas = false;
        }
        final l = j[widget.pedidos ? 'pedidos' : 'proformas'];
        _items = l is List
            ? [
                for (final x in l)
                  if (x is Map) Map<String, dynamic>.from(x),
              ]
            : const [];
      });
    } catch (_) {
      if (!mounted || yo != _pedido) return;
      setState(() {
        _cargando = false;
        _error = 'Sin conexión: las cotizaciones y pedidos del servidor se consultan con internet. Las de este equipo están en «Este equipo».';
      });
    }
  }

  void _aviso(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> _tocar(Map<String, dynamic> p) async {
    final numero = _t(p['Numero']);
    if (!widget.pedidos) {
      Navigator.pop(context, ('servidor', numero));
      return;
    }
    final est = _n(p['PedidoEstado']).toInt();
    if (est == 2 && _t(p['FacturaNumero']).isEmpty) {
      // Ya se abrió: su proforma sigue viva → se abre esa (igual que la web con proforma_vigente).
      final gen = _t(p['ProformaNumeroGenerada']);
      if (gen.length == 20) Navigator.pop(context, ('servidor', gen));
      return;
    }
    if (est != 1) return; // facturado o anulado: la tarjeta ya lo dice
    if (!_puedeAbrir) {
      return _aviso('No tiene permiso para abrir pedidos (532)');
    }
    final ok = await confirmar(
      context,
      'Abrir pedido',
      'Se creará una PROFORMA nueva con la copia del pedido N° ${_corto(numero)}. ¿Abrir el pedido?',
      'Abrir',
    );
    if (ok && mounted) Navigator.pop(context, ('pedido', numero));
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
        children: [
          if (!widget.pedidos) _filtroUsuario(),
          _filtroFechasVendedor(),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error.isNotEmpty)
            _mensaje(_error, error: true)
          else if (_items.isEmpty)
            _mensaje(
              widget.filtro.isNotEmpty
                  ? 'No se encontró «${widget.filtro}»'
                  : widget.pedidos
                  ? 'Sin pedidos'
                  : _desde == null
                  ? 'Sin cotizaciones guardadas en el servidor (últimos 3 meses)'
                  : 'Sin cotizaciones en esas fechas',
            )
          else ...[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(
                '${_items.length} ${widget.pedidos ? (_items.length == 1 ? 'pedido' : 'pedidos') : (_items.length == 1 ? 'cotización' : 'cotizaciones')} en el servidor',
                style: const TextStyle(fontSize: 13, color: _Fm.suave),
              ),
            ),
            for (final p in _items) _tarjeta(p),
          ],
        ],
      ),
    );
  }

  Widget _mensaje(String t, {bool error = false}) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      t,
      textAlign: TextAlign.center,
      style: TextStyle(color: error ? Marca.rojo : _Fm.suave),
    ),
  );

  /// Mías / Todas: «Todas» pide el 069 (sin él queda gris con su aviso; el servidor igual fuerza «mías»).
  Widget _filtroUsuario() {
    Widget boton(String t, bool sel, VoidCallback? f, IconData ico) {
      final apagado = f == null;
      final color = sel
          ? Colors.white
          : apagado
          ? const Color(0xFF9CA3AF)
          : _Fm.navy1;
      return Expanded(
        child: Material(
          color: sel
              ? _Fm.navy1
              : apagado
              ? const Color(0xFFE5E7EB)
              : Colors.white,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: f,
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: sel ? _Fm.navy1 : _Fm.borde),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(ico, size: 17, color: color),
                  const SizedBox(width: 5),
                  Text(
                    t,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: sel ? Colors.white : color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    void elegir(bool v) {
      if (v == _todas) return;
      setState(() {
        _todas = v;
        if (!v) _vendedor = '';
      });
      _cargar();
    }

    final todas = boton(
      'Todas',
      _todas,
      _puedeOtros ? () => elegir(true) : null,
      Icons.groups_outlined,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          boton('Mías', !_todas, () => elegir(false), Icons.person_outline),
          const SizedBox(width: 6),
          if (_puedeOtros)
            todas
          else
            Expanded(
              child: Tooltip(
                message: 'No tiene permiso (069) para ver cotizaciones de otros usuarios',
                child: Row(children: [todas]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tarjeta(Map<String, dynamic> p) {
    final cod = _t(p['ClienteID']);
    final generico = const {'', 'SN', '0'}.contains(cod.toUpperCase());
    final nombre = generico
        ? _t(p['ClienteNombre'])
        : (_t(p['ClienteNombreComercial']).isEmpty
              ? _t(p['ClienteNombre'])
              : _t(p['ClienteNombreComercial']));
    final moneda = _t(p['MonedaCodigo']);
    final total = _n(p['Total']);
    final items = _n(widget.pedidos ? p['Items'] : p['TotalLineas']).toInt();
    final fecha = _fecha(widget.pedidos ? p['FechaEnvio'] : p['Fecha']);
    Widget? chip;
    if (widget.pedidos) {
      final est = _n(p['PedidoEstado']).toInt();
      chip = est == 9
          ? _fmEtiqueta('Anulado', const Color(0xFFFEE2E2), Marca.rojo)
          : est == 2
          ? (_t(p['FacturaNumero']).isNotEmpty
                ? _fmEtiqueta(
                    'Facturado ${_corto(p['FacturaNumero'])}',
                    const Color(0xFFDCFCE7),
                    const Color(0xFF15803D),
                  )
                : _fmEtiqueta(
                    'Proforma ${_corto(p['ProformaNumeroGenerada'])}',
                    const Color(0xFFDBEAFE),
                    _Fm.acento,
                  ))
          : _fmEtiqueta(
              'Pendiente',
              const Color(0xFFFEF3C7),
              const Color(0xFFB45309),
            );
    } else if (_t(p['EstadoNombre']).isNotEmpty) {
      chip = _fmEtiqueta(
        _t(p['EstadoNombre']),
        const Color(0xFFE2E8F0),
        _Fm.tinta,
      );
    }
    final numero = _t(widget.pedidos ? p['NumeroCorto'] : '').isNotEmpty
        ? _t(p['NumeroCorto'])
        : _corto(p['Numero']);
    // Dos renglones, como la web (dueño 6-dic): [código] nombre / fecha · número · estado · ítems ····· total.
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(3),
          side: const BorderSide(color: _Fm.borde),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(3),
          onTap: () => _tocar(p),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _fmEtiqueta(
                      generico ? 'SN' : cod,
                      const Color(0xFFE2E8F0),
                      _Fm.acento,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        nombre.isEmpty ? 'Cliente General (SN)' : nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: _Fm.tinta,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            fecha,
                            style: const TextStyle(
                              fontSize: 12,
                              color: _Fm.suave,
                            ),
                          ),
                          Text(
                            numero,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _Fm.tinta,
                            ),
                          ),
                          ?chip,
                          Text(
                            '$items ${items == 1 ? 'ítem' : 'ítems'}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: _Fm.suave,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${moneda.isEmpty || moneda == 'CRC' ? '₡' : '$moneda '}${fmt(total)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension _CotServidorAcciones on _EstadoCaja {
  /// Pedido: pedido_abrir lo copia en una proforma NUEVA (y lo marca procesado) → se abre esa proforma.
  Future<void> _fmAbrirPedido(String numero) async {
    final j = await _fmPost('$_rutaCotServidor?paso=abrir', {
      'numero': numero,
    }, 'Abriendo pedido…');
    if (j == null || !mounted) return;
    final n = '${j['proforma_numero'] ?? ''}'.trim();
    if (n.length != 20) {
      return _aviso(
        'El servidor no devolvió la proforma del pedido.',
        error: true,
      );
    }
    return _fmAbrirServidor(n);
  }

  /// Carga en la venta del equipo una cotización del servidor, con su cliente y el trato de cada línea.
  Future<void> _fmAbrirServidor(String numero) async {
    if (doc.cotizacionServidor == numero && doc.lineas.isNotEmpty) {
      return _aviso('Esa cotización ya está abierta.');
    }
    // La venta a medias se guarda sola en «Este equipo» (como al retomar una proforma).
    if (doc.lineas.isNotEmpty && !await _guardarProforma()) return;
    if (!mounted) return;
    final j = await _fmPost('$_rutaCotServidor?paso=obtener', {
      'numero': numero,
    }, 'Abriendo cotización…');
    if (j == null || !mounted) return;
    final p = (j['proforma'] as Map?) ?? const {};
    if (j['exists'] != true || p.isEmpty) {
      return _aviso('Esa cotización ya no está en el servidor.', error: true);
    }
    final moneda = '${p['MonedaCodigo'] ?? ''}'.trim().toUpperCase();
    double n(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    // En otra moneda (11-dic, Cambiar moneda): la venta se abre en ESA moneda con su tipo de cambio (o el del equipo).
    final tcCot = n(p['MonedaTipoCambio']) > 1
        ? n(p['MonedaTipoCambio'])
        : widget.datos.tipoCambio(moneda);
    if (moneda.isNotEmpty && moneda != 'CRC' && !(tcCot > 1)) {
      return _aviso(
        'La cotización está en $moneda y el equipo no tiene su tipo de cambio: refresque los datos.',
        error: true,
      );
    }
    String t(Object? v) => '${v ?? ''}'.trim();
    _cambio(() {
      doc.nuevo();
      _sel = -1;
      if (moneda.isNotEmpty && moneda != 'CRC') {
        doc
          ..moneda = moneda
          ..tipoCambio = tcCot;
      }
    });
    final codCli = t(p['ClienteID']);
    final cli = widget.datos.cliente(codCli);
    if (cli != null) {
      _cambio(() => doc.asignarCliente(Map.of(cli)));
    } else if (t(p['ClienteNombre']).isNotEmpty) {
      _cambio(() => doc.cliente['nombre'] = t(p['ClienteNombre']));
    }
    var lineas = 0;
    final faltan = <String>[], avisos = <String>[];
    for (final l in (j['lineas'] as List?) ?? const []) {
      if (l is! Map) continue;
      final cod = t(l['ArticuloCodigo']);
      final art = widget.datos.articuloExacto(cod);
      if (art == null) {
        faltan.add(cod);
        continue;
      }
      final c = n(l['ArticuloCantidad']);
      final bod = t(l['ArticuloBodegaCodigo']);
      final nivel = n(l['ArticuloTipoPrecio']).toInt();
      final antes = doc.lineas.length;
      await _fmAgregarDesde(
        art,
        c == c.truncateToDouble() ? '${c.toInt()}' : '$c',
        bod == '0' ? '' : bod,
        nivel > 0 ? nivel : doc.nivelActual(),
      );
      if (doc.lineas.length > antes && _sel >= 0) {
        doc.lineas[_sel].serie = t(
          l['ArticuloSerie'],
        ); // «Detalle / Serie» de la línea
        avisos.addAll(
          doc.repetirTrato(
            _sel,
            nivel: nivel,
            precio: n(l['ArticuloVenta']),
            descuento: n(l['ArticuloDescuentoPorcentage']),
          ),
        );
        lineas++;
      }
    }
    _cambio(() {
      doc.cotizacionServidor = numero;
      if (t(p['Detalle']).isNotEmpty) doc.notas = t(p['Detalle']);
    });
    final corto = numero.replaceFirst(RegExp(r'^0+'), '');
    _aviso(
      'Cotización $corto abierta: $lineas ${lineas == 1 ? 'línea' : 'líneas'}'
      '${faltan.isEmpty ? '' : ' · ${faltan.length} ya no están en el equipo (${faltan.take(3).join(', ')})'}'
      '${avisos.isEmpty ? '' : ' · ${avisos.toSet().join(' · ')}'}'
      '. Al facturar, la del servidor pasa a histórico.',
      error: faltan.isNotEmpty || avisos.isNotEmpty,
    );
    _foco();
  }
}
