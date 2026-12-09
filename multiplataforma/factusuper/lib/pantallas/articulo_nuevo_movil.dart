// FactuMóvil — Buscar › «Agregar nuevo artículo» = asistente MX-013 de la web (#3957, dueño 9-dic-2026: «hacelos
// todos»; web #2111: components/shared/articulos/articulo_asistente/articulo_asistente.js).
//
// UNA pregunta por pantalla y «Siguiente» hasta terminar. Dos caminos:
//   similar → elegir el parecido · código · nombre · costo y precio · revisar
//   cero    → código · nombre · categoría · subcategoría · CABYS · producto o servicio · IVA · (actividad) · costo y
//             precio · revisar
// 🔑 Todo lo hace el servidor con los MISMOS archivos de la web (apis/shared/venta/factusuper/articulo_nuevo_paso.php,
//    portero → apis/shared/articulos/…): catálogos, CABYS (también con IA), consecutivo, validaciones, categoría nueva
//    (#3671), código ocupado (#1449) y los precios en `clonar_precios` (#1272). Esta pantalla replica las preguntas y
//    las cuentas de precio (armarEnvio) de la web; permiso 411. Necesita internet.
// 🔑 Al terminar devuelve el código: la caja baja los cambios (el artículo nuevo entra a la copia del equipo) y lo deja
//    buscado, listo para «+ Agregar» (como la web).
part of 'caja.dart';

const _rutaArtNuevo = '/apis/shared/venta/factusuper/articulo_nuevo_paso.php';

class _ArticuloNuevo extends StatefulWidget {
  final String llave, cajero, buscar;
  const _ArticuloNuevo({
    required this.llave,
    required this.cajero,
    this.buscar = '',
  });
  @override
  State<_ArticuloNuevo> createState() => _EstadoArticuloNuevo();
}

class _EstadoArticuloNuevo extends State<_ArticuloNuevo> {
  static const _nombres = {
    'similar': 'Producto similar',
    'codigo': 'Código',
    'nombre': 'Nombre',
    'categoria': 'Categoría',
    'subcategoria': 'Subcategoría',
    'cabys': 'CABYS',
    'tipo': 'Producto o servicio',
    'iva': 'IVA',
    'actividad': 'Actividad económica',
    'precio': 'Costo y precio',
    'resumen': 'Revisar',
  };

  late final Conexion _con = Conexion(
    llave: widget.llave,
    cajero: widget.cajero,
  );
  Map<String, dynamic>? _d; // catálogos
  String _errorCarga = '';
  String _error = '';
  bool _ocupado = false;
  List<String> _pasos = [];
  int _idx = -1; // -1 = elegir camino
  (String, String)? _creado; // (código, nombre)

  // Respuestas (A de la web).
  String _modo = '';
  String _codigoModo = 'auto';
  String _naturaleza = '', _tarifa = '', _actividad = '';
  String _cabys = '', _cabysNombre = '';
  double? _cabysImpuesto;
  Map<String, dynamic>? _similar; // {data, precios}
  final _codigo = TextEditingController();
  final _nombre = TextEditingController();
  final _categoria = TextEditingController();
  final _subcategoria = TextEditingController();
  final _costo = TextEditingController();
  final Map<int, TextEditingController> _precios = {};
  final _simQ = TextEditingController();
  final _cabQ = TextEditingController();
  List<Map<String, dynamic>>? _simRes, _cabRes;
  bool _buscando = false, _iaBuscando = false;
  Timer? _espera;

  static String _t(Object? v) => '${v ?? ''}'.trim();
  static double _n(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  static double _r(double n, [int d = 2]) {
    final f = math.pow(10, d);
    return (n * f).round() / f;
  }

  /// Monto tecleado → número (acepta 1500 · 1,500.50 · 1500,50 · 1.500,50). NaN = no es número, null = vacío.
  static double? _monto(String txt) {
    var s = txt.replaceAll(RegExp(r'\s'), '');
    if (s.isEmpty) return null;
    final coma = s.lastIndexOf(','), punto = s.lastIndexOf('.');
    if (coma != -1 && punto != -1) {
      s = coma > punto
          ? s.replaceAll('.', '').replaceFirst(',', '.')
          : s.replaceAll(',', '');
    } else if (coma != -1) {
      s = RegExp(r',\d{1,2}$').hasMatch(s)
          ? s.replaceFirst(',', '.')
          : s.replaceAll(',', '');
    }
    return RegExp(r'^\d+(\.\d+)?$').hasMatch(s) ? double.parse(s) : double.nan;
  }

  @override
  void initState() {
    super.initState();
    _simQ.text = widget.buscar;
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _con.cerrar();
    for (final c in [
      _codigo,
      _nombre,
      _categoria,
      _subcategoria,
      _costo,
      _simQ,
      _cabQ,
      ..._precios.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _pedir(
    String paso, [
    Map<String, dynamic> cuerpo = const {},
  ]) => _con.post(
    '$_rutaArtNuevo?paso=$paso',
    cuerpo,
    espera: Duration(seconds: paso == 'cabysia' ? 60 : 25),
  );

  Future<void> _cargar() async {
    try {
      final j = await _pedir('datos');
      if (!mounted) return;
      setState(() {
        if (j['success'] == true) {
          _d = j;
        } else {
          _errorCarga = _t(j['error']).isEmpty
              ? 'No se pudo abrir el asistente.'
              : _t(j['error']);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorCarga = e is ErrorConexion && !e.sinInternet
            ? e.mensaje
            : 'Crear un artículo necesita internet.',
      );
    }
  }

  // ── IVA y precios (mismas cuentas que la web) ──
  List<Map<String, dynamic>> _lista(String k) => [
    for (final x in (_d?[k] as List? ?? const []))
      if (x is Map) Map<String, dynamic>.from(x),
  ];

  double get _ivaPct {
    if (_modo == 'similar') return _n((_similar?['data'] as Map?)?['Impuesto']);
    final t = _lista('tarifas').where((x) => _t(x['Cod']) == _tarifa);
    return t.isEmpty ? 0 : _n(t.first['Porcentaje']);
  }

  String get _monedaDefecto =>
      _t(_d?['moneda']).isEmpty ? 'CRC' : _t(_d?['moneda']);

  /// Niveles del artículo a crear: (n, moneda, origen).
  List<(int, String, Map<String, dynamic>?)> get _niveles {
    if (_modo == 'similar') {
      final l = [
        for (final p in (_similar?['precios'] as List? ?? const []))
          if (p is Map)
            (
              int.tryParse(_t(p['NumeroPrecio'])) ?? 0,
              _t(p['MonedaCodigo']).isEmpty
                  ? _monedaDefecto
                  : _t(p['MonedaCodigo']),
              Map<String, dynamic>.from(p),
            ),
      ].where((x) => x.$1 > 0).toList()..sort((a, b) => a.$1.compareTo(b.$1));
      return l;
    }
    final ns = (_d?['niveles'] as List? ?? const [1]);
    return [
      for (final n in ns)
        if ((int.tryParse('$n') ?? 0) > 0)
          (int.parse('$n'), _monedaDefecto, null),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
  }

  String get _monedaArticulo {
    final m = _modo == 'similar'
        ? _t((_similar?['data'] as Map?)?['Cod_TipoMoneda'])
        : '';
    return m.isEmpty ? _monedaDefecto : m;
  }

  static double _margen(double costo, double precio, String sobre) {
    if (costo <= 0 || precio <= 0) return 0;
    if (precio > costo * 999) return 99999.9999;
    return sobre.toUpperCase() == 'VENTA'
        ? _r((1 - costo / precio) * 100, 4)
        : _r((precio / costo - 1) * 100, 4);
  }

  TextEditingController _precio(int n) =>
      _precios.putIfAbsent(n, TextEditingController.new);

  // ── caminos y pasos ──
  void _elegirModo(String m) {
    _modo = m;
    _codigoModo = 'auto';
    _naturaleza = _tarifa = _actividad = _cabys = _cabysNombre = '';
    _cabysImpuesto = null;
    _similar = null;
    for (final c in [_codigo, _nombre, _categoria, _subcategoria, _costo]) {
      c.clear();
    }
    for (final c in _precios.values) {
      c.clear();
    }
    if (m == 'similar') {
      _pasos = ['similar', 'codigo', 'nombre', 'precio', 'resumen'];
    } else {
      _pasos = [
        'codigo',
        'nombre',
        'categoria',
        'subcategoria',
        'cabys',
        'tipo',
        'iva',
      ];
      final acts = _lista('actividades');
      if (acts.length > 1) {
        _pasos.add('actividad');
        final pr = _t(_d?['actividad_principal']);
        if (acts.any((a) => _t(a['Cod']) == pr)) _actividad = pr;
      } else if (acts.length == 1) {
        _actividad = _t(acts.first['Cod']);
      }
      _pasos.addAll(['precio', 'resumen']);
    }
    _ir(0);
  }

  void _ir(int n) {
    final id = _pasos[n];
    setState(() {
      _idx = n;
      _error = '';
    });
    if (id == 'similar' && _simQ.text.trim().isNotEmpty && _similar == null) {
      _buscarSimilar();
    }
    if (id == 'cabys') {
      if (_cabQ.text.isEmpty) _cabQ.text = _palabraClave(_nombre.text);
      if (_cabys.isEmpty && _cabQ.text.trim().length >= 3) _buscarCabys();
    }
    if (id == 'tipo' && _naturaleza.isEmpty) {
      _naturaleza = RegExp(r'^[5-9]\d{12}$').hasMatch(_cabys) ? '2' : '1';
    }
    if (id == 'iva' && _tarifa.isEmpty) {
      final pct = _cabysImpuesto ?? 13;
      final t = _lista('tarifas')
          .where((x) => (_n(x['Porcentaje']) - pct).abs() < 0.001);
      if (t.isNotEmpty) _tarifa = _t(t.first['Cod']);
    }
  }

  static String _palabraClave(String nombre) {
    final limpia = RegExp(r'[^A-Za-zÁÉÍÓÚÜÑáéíóúüñ]');
    for (final w in nombre.split(RegExp(r'\s+'))) {
      final p = w.replaceAll(limpia, '');
      if (p.length >= 4) return p;
    }
    return '';
  }

  Future<void> _buscarSimilar() async {
    final q = _simQ.text.trim();
    if (q.isEmpty) return setState(() => _simRes = null);
    setState(() => _buscando = true);
    try {
      final j = await _pedir('buscar', {'q': q});
      if (!mounted || _simQ.text.trim() != q) return;
      setState(() {
        _simRes = [
          for (final a in (j['articulos'] as List? ?? const []))
            if (a is Map) Map<String, dynamic>.from(a),
        ];
      });
    } catch (_) {
      if (mounted) setState(() => _simRes = const []);
      _ponerError('No se pudo buscar. Revise la conexión e intente de nuevo.');
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  void _ponerError(String e) {
    if (mounted) setState(() => _error = e);
  }

  Future<void> _elegirSimilar(String cod) async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _error = '';
    });
    try {
      final j = await _pedir('ficha', {'codigo': cod});
      if (j['status'] != 'success' || j['data'] is! Map) {
        throw ErrorConexion(
          _t(j['message']).isEmpty
              ? 'No se pudo abrir ese artículo.'
              : _t(j['message']),
        );
      }
      final data = Map<String, dynamic>.from(j['data'] as Map);
      _similar = {'data': data, 'precios': j['articulo_precios'] ?? const []};
      _nombre.text = _t(data['Descripcion']);
      final costo = _n(data['DBCosto']);
      _costo.text = costo > 0 ? '${_r(costo)}' : '';
      final iva = _n(data['Impuesto']);
      for (final c in _precios.values) {
        c.clear();
      }
      final nv = _niveles;
      if (nv.isNotEmpty) {
        final base = _n(nv.first.$3?['Precio']);
        if (base > 0)
          _precio(nv.first.$1).text = '${_r(base * (1 + iva / 100))}';
      }
      setState(() => _simRes = null);
    } catch (e) {
      _ponerError(
        e is ErrorConexion ? e.mensaje : 'No se pudo abrir ese artículo.',
      );
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _buscarCabys() async {
    final q = _cabQ.text.trim();
    if (q.length < 3) {
      return _ponerError('Escriba al menos 3 letras.');
    }
    setState(() {
      _buscando = true;
      _error = '';
    });
    try {
      final j = await _pedir('cabys', {'q': q});
      if (!mounted) return;
      setState(() {
        _cabRes = j['success'] != true
            ? const []
            : j['tipo'] == 'exacto'
            ? [
                {
                  'codigo': j['codigo'],
                  'nombre': j['nombre'],
                  'impuesto': j['impuesto'],
                },
              ]
            : [
                for (final c in (j['resultados'] as List? ?? const []))
                  if (c is Map) Map<String, dynamic>.from(c),
              ];
      });
    } catch (_) {
      _ponerError('No se pudo buscar. Revise la conexión e intente de nuevo.');
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  void _ponerCabys(Object? codigo, Object? nombre, Object? impuesto) {
    setState(() {
      _cabys = _t(codigo);
      _cabysNombre = _t(nombre);
      _cabysImpuesto = _t(impuesto).isEmpty ? null : _n(impuesto);
      _naturaleza = _tarifa = ''; // dependen del CABYS: se vuelven a proponer
      _cabRes = null;
      _error = '';
    });
  }

  Future<void> _cabysIA() async {
    setState(() {
      _iaBuscando = true;
      _error = '';
    });
    const fallo =
        'El sistema no lo pudo encontrar solo. Búsquelo con una palabra arriba.';
    try {
      final j = await _pedir('cabysia', {
        'nombre': _nombre.text.trim(),
        'categoria': _categoria.text.trim().toUpperCase(),
        'subcategoria': _subcategoria.text.trim().toUpperCase(),
      });
      if (j['ok'] == true && _t(j['codigo']).isNotEmpty) {
        _ponerCabys(j['codigo'], j['nombre'], j['impuesto']);
      } else {
        _ponerError(
          _t(j['error'] ?? j['message']).isEmpty
              ? fallo
              : _t(j['error'] ?? j['message']),
        );
      }
    } catch (_) {
      _ponerError(fallo);
    } finally {
      if (mounted) setState(() => _iaBuscando = false);
    }
  }

  // ── validar el paso actual ──
  Future<String> _validar(String id) async {
    switch (id) {
      case 'similar':
        return _similar != null
            ? ''
            : 'Busque el producto parecido y tóquelo en la lista.';
      case 'codigo':
        if (_codigoModo == 'auto') return '';
        final c = _codigo.text.trim();
        if (c.isEmpty) return 'Escriba el código, o toque «Automático».';
        final j = await _pedir('ficha', {'codigo': c});
        if (j['status'] == 'success' && j['data'] is Map) {
          final dn = _t((j['data'] as Map)['Descripcion']);
          return 'El código «$c» ya lo usa el artículo «${dn.isEmpty ? 'sin nombre' : dn}». Escriba otro, o toque «Automático».';
        }
        if (j['status'] != 'not_found') {
          return _t(j['message']).isEmpty
              ? 'No se pudo revisar el código. Intente de nuevo.'
              : _t(j['message']);
        }
        return '';
      case 'nombre':
        return _nombre.text.trim().isNotEmpty
            ? ''
            : 'Escriba el nombre del artículo.';
      case 'categoria':
        final v = _categoria.text.trim().toUpperCase();
        if (_categoria.text != v) _categoria.text = v;
        return v.isNotEmpty
            ? ''
            : 'Toque una categoría de la lista, o escriba una nueva.';
      case 'subcategoria':
        final v = _subcategoria.text.trim().toUpperCase();
        if (_subcategoria.text != v) _subcategoria.text = v;
        return v.isNotEmpty
            ? ''
            : 'Toque una subcategoría de la lista, o escriba una nueva.';
      case 'cabys':
        return _cabys.isNotEmpty || _d?['requiere_cabys_actividad'] != true
            ? ''
            : 'Falta elegir el CABYS: búsquelo y tóquelo en la lista.';
      case 'tipo':
        return _naturaleza.isNotEmpty ? '' : 'Toque una de las opciones.';
      case 'iva':
        return _tarifa.isNotEmpty ? '' : 'Toque el IVA que le corresponde.';
      case 'actividad':
        return _actividad.isNotEmpty || _d?['requiere_cabys_actividad'] != true
            ? ''
            : 'Toque la actividad económica.';
      case 'precio':
        final nv = _niveles;
        final costo = _monto(_costo.text.trim());
        if (costo != null && costo.isNaN)
          return 'El costo tiene que ser un número. Ej: 1500';
        for (final x in nv) {
          final v = _monto(_precio(x.$1).text.trim());
          if (v != null && v.isNaN)
            return 'El precio ${x.$1} tiene que ser un número. Ej: 2500';
          if (v != null &&
              v > 0 &&
              x.$2 == _monedaArticulo &&
              (costo ?? 0) > 0 &&
              v / (1 + _ivaPct / 100) + 0.005 < costo!) {
            return '${nv.length > 1 ? 'El precio ${x.$1}' : 'El precio'} queda por debajo del costo. Suba el precio o revise el costo.';
          }
        }
        if (nv.isNotEmpty &&
            ((_monto(_precio(nv.first.$1).text.trim()) ?? 0) <= 0)) {
          return 'Escriba en cuánto lo vende.';
        }
        return '';
    }
    return '';
  }

  // ── armar lo que se envía (armarEnvio de la web) ──
  (Map<String, String>, double, List<Map<String, dynamic>>) _armar() {
    final costo = _r(_monto(_costo.text.trim()) ?? 0, 4);
    final iva = _ivaPct, monArt = _monedaArticulo;
    final nv = _niveles;
    double neto0(int n) {
      final v = _monto(_precio(n).text.trim());
      return v == null || v.isNaN ? 0 : v;
    }

    final netoPrincipal = nv.isEmpty ? 0.0 : neto0(nv.first.$1);
    final monedaPrincipal = nv.isEmpty ? monArt : nv.first.$2;
    final basePrincipalViejo = nv.isEmpty ? 0.0 : _n(nv.first.$3?['Precio']);
    final precios = <Map<String, dynamic>>[];
    for (final x in nv) {
      final o = x.$3 ?? const <String, dynamic>{};
      var neto = neto0(x.$1);
      if (neto <= 0) {
        final viejo = _n(o['Precio']);
        if (viejo > 0 && basePrincipalViejo > 0) {
          neto = _r(
            viejo *
                (1 + iva / 100) *
                (netoPrincipal / (basePrincipalViejo * (1 + iva / 100))),
          );
        } else if (x.$2 == monedaPrincipal) {
          neto = netoPrincipal;
        } else {
          neto = _r(viejo * (1 + iva / 100));
        }
      }
      final base = _r(neto / (1 + iva / 100), 4);
      final sobre =
          (_t(o['MargenSobre']).isEmpty ? 'COSTO' : _t(o['MargenSobre']))
              .toUpperCase();
      final red = double.tryParse(_t(o['RedondeoPrecio']));
      precios.add({
        'NumeroPrecio': x.$1,
        'MonedaCodigo': x.$2,
        'Precio': base,
        'Margen': x.$2 == monArt
            ? _margen(costo, base, sobre)
            : _n(o['Margen']),
        'MargenSobre': sobre,
        'PrecioAuto': _t(o['PrecioAuto']) == '1' ? 1 : 0,
        'PrecioEspecial': _t(o['PrecioEspecial']) == '1' ? 1 : 0,
        'PrecioCompuesto': _t(o['PrecioCompuesto']) == '1' ? 1 : 0,
        'DescuentoFijo': _n(o['DescuentoFijo']),
        'DescuentoMaximo': _n(o['DescuentoMaximo']),
        'UtilidadMinima': _n(o['UtilidadMinima']),
        'DescuentoCaja': _n(o['DescuentoCaja']),
        'RedondeoPrecio': red ?? 0.01,
        '_neto': neto,
      });
    }
    late Map<String, String> campos;
    if (_modo == 'similar') {
      final s = (_similar!['data'] as Map);
      String t(String k) => _t(s[k]);
      campos = {
        'Categoria': t('Categoria'),
        'SubCategoria': t('SubCategoria'),
        'Cod_NaturalezaArticulo': t('Cod_NaturalezaArticulo'),
        'CodTarifaImpuesto': t('CodTarifaImpuesto'),
        'Impuesto': t('Impuesto'),
        'CodigoCabys': t('CodigoCabys'),
        'ActividadEconomica': t('ActividadEconomica'),
        'Cod_TipoMoneda': t('Cod_TipoMoneda').isEmpty
            ? _monedaDefecto
            : t('Cod_TipoMoneda'),
        'CodProveedor': t('CodProveedor'),
        'UnidadMedida': t('UnidadMedida'),
        'UnidadesXMedida': t('UnidadesXMedida').isEmpty
            ? '1'
            : t('UnidadesXMedida'),
        'Marca': t('Marca'),
        'Clase': t('Clase'),
        'Minimo': t('Minimo'),
        'Maximo': t('Maximo'),
        'Comision': t('Comision'),
        'ComisionFija': t('ComisionFija'),
        'TipoConsumoSac': t('TipoConsumoSac'),
        'CuentaContable': t('CuentaContable'),
        'DbArticuloOrigenCosto': t('DbArticuloOrigenCosto').isEmpty
            ? '1'
            : t('DbArticuloOrigenCosto'),
        'FormaFarmaceuticaCodigo': t('FormaFarmaceuticaCodigo'),
        'PartidaArancelaria': t('PartidaArancelaria'),
      };
      for (final k in [
        'Sobregira',
        'Fraccionamiento',
        'RequiereSerie',
        'MostrarEnWeb',
        'MostrarEnMenuRestaurante',
      ]) {
        campos[k] = (t(k) == '1' || t(k).toLowerCase() == 'true') ? '1' : '0';
      }
    } else {
      campos = {
        'Categoria': _categoria.text.trim().toUpperCase(),
        'SubCategoria': _subcategoria.text.trim().toUpperCase(),
        'Cod_NaturalezaArticulo': _naturaleza,
        'CodTarifaImpuesto': _tarifa,
        'Impuesto': iva == iva.truncateToDouble() ? '${iva.toInt()}' : '$iva',
        'CodigoCabys': _cabys,
        'ActividadEconomica': _actividad,
        'Cod_TipoMoneda': _monedaDefecto,
        'CodProveedor': 'PND',
        'UnidadesXMedida': '1',
        'DbArticuloOrigenCosto': '1',
      };
    }
    return (campos, costo, precios);
  }

  Future<void> _crear() async {
    final (campos, costo, precios) = _armar();
    var codigo = _codigoModo == 'auto' ? '' : _codigo.text.trim();
    if (_codigoModo == 'auto') {
      try {
        final jc = await _pedir('codigo');
        codigo = jc['success'] == true ? _t(jc['codigo']) : '';
      } catch (_) {
        codigo = '';
      }
    }
    final envio = <String, dynamic>{
      'Cod_Articulo': codigo,
      'Descripcion': _nombre.text.trim(),
      for (final e in campos.entries)
        if (e.value.isNotEmpty) e.key: e.value,
      for (final k in [
        'DBCosto',
        'DbCostoUltimo',
        'DbCostoPromedio',
        'CostoBrutoCompra',
      ])
        k: '$costo',
      'clonar_precios': jsonEncode([
        for (final p in precios) Map.of(p)..remove('_neto'),
      ]),
    };
    var j = await _pedir('guardar', {'campos': envio});
    if (j['codigo'] == 'CATEGORIA_NUEVA') {
      final ok =
          j['puede_crear'] == true &&
          mounted &&
          await confirmar(
            context,
            'Categoría nueva',
            _t(j['message']),
            'Crear',
          );
      if (!ok) {
        _ir(
          _pasos.indexOf(
            j['campo'] == 'SubCategoria' ? 'subcategoria' : 'categoria',
          ),
        );
        throw ErrorConexion(
          j['puede_crear'] == true
              ? 'Elija la categoría de la lista.'
              : _t(j['message']),
        );
      }
      envio['confirmar_categoria_nueva'] = '1';
      j = await _pedir('guardar', {'campos': envio});
    }
    if (j['status'] != 'success') {
      if (_t(j['codigo_en_uso']).isNotEmpty) {
        _codigoModo = 'manual';
        _ir(_pasos.indexOf('codigo'));
      }
      throw ErrorConexion(
        _t(j['message'] ?? j['error']).isEmpty
            ? 'No se pudo crear el artículo.'
            : _t(j['message'] ?? j['error']),
      );
    }
    final nombre = _d?['nombre_mayuscula'] == true
        ? _nombre.text.trim().toUpperCase()
        : _nombre.text.trim();
    setState(
      () => _creado = (
        _t(j['nuevo_codigo']).isEmpty ? codigo : _t(j['nuevo_codigo']),
        nombre,
      ),
    );
  }

  Future<void> _siguiente() async {
    if (_ocupado) return;
    if (_creado != null) return Navigator.pop(context, _creado!.$1);
    final id = _pasos[_idx];
    setState(() {
      _ocupado = true;
      _error = '';
    });
    var seguir = false;
    try {
      final msg = await _validar(id);
      if (msg.isNotEmpty) {
        _ponerError(msg);
      } else if (id == 'resumen') {
        await _crear();
      } else {
        seguir = true;
      }
    } catch (e) {
      _ponerError(
        e is ErrorConexion
            ? e.mensaje
            : 'No se pudo continuar. Intente de nuevo.',
      );
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
    if (seguir && mounted) _ir(_idx + 1);
  }

  void _atras() {
    if (_ocupado || _creado != null) return;
    if (_idx <= 0) {
      setState(() {
        _idx = -1;
        _error = '';
      });
      return;
    }
    _ir(_idx - 1);
  }

  Future<void> _salir() async {
    if (_creado != null) return Navigator.pop(context, _creado!.$1);
    if (_idx >= 0 &&
        !await confirmar(
          context,
          'Salir',
          '¿Salir sin crear el artículo? Se pierde lo que lleva escrito.',
          'Salir',
        )) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  // ── pantalla ──
  @override
  Widget build(BuildContext context) {
    final id = _idx >= 0 ? _pasos[_idx] : '';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (hecho, _) {
        if (!hecho) _salir();
      },
      child: Scaffold(
        backgroundColor: _Fm.fondo,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Container(
            padding: EdgeInsets.fromLTRB(
              12,
              MediaQuery.paddingOf(context).top + 8,
              6,
              8,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [_Fm.navy1, _Fm.navy2]),
            ),
            child: Row(
              children: [
                const Icon(Icons.add_box_outlined, color: Colors.white),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Agregar nuevo artículo',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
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
                    'MX-013',
                    style: TextStyle(color: Colors.white70, fontSize: 10),
                  ),
                ),
                IconButton(
                  key: const Key('mx013-cerrar'),
                  onPressed: _salir,
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
        body: _d == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _errorCarga.isEmpty
                      ? const CircularProgressIndicator()
                      : Text(
                          _errorCarga,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Marca.rojo),
                        ),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_idx >= 0 && _creado == null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Paso ${_idx + 1} de ${_pasos.length} · ${_nombres[id]}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: _Fm.suave,
                            ),
                          ),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: (_idx + 1) / _pasos.length,
                            minHeight: 5,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: ListView(
                      key: ValueKey('mx013-$id-${_creado != null}'),
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                      children: _creado != null
                          ? _listo()
                          : _idx < 0
                          ? _inicio()
                          : _paso(id),
                    ),
                  ),
                  if (_error.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Text(
                        _error,
                        key: const Key('mx013-error'),
                        style: const TextStyle(color: Marca.rojo),
                      ),
                    ),
                  if (_idx >= 0 || _creado != null)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                        child: Row(
                          children: [
                            if (_creado == null)
                              OutlinedButton.icon(
                                key: const Key('mx013-atras'),
                                onPressed: _ocupado ? null : _atras,
                                icon: const Icon(Icons.arrow_back),
                                label: const Text('Atrás'),
                              ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.icon(
                                key: const Key('mx013-siguiente'),
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      id == 'resumen' || _creado != null
                                      ? const Color(0xFF16A34A)
                                      : null,
                                  minimumSize: const Size.fromHeight(46),
                                ),
                                onPressed: _ocupado ? null : _siguiente,
                                icon: _ocupado
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(
                                        _creado != null || id == 'resumen'
                                            ? Icons.check
                                            : Icons.arrow_forward,
                                      ),
                                label: Text(
                                  _creado != null
                                      ? 'Continuar'
                                      : _ocupado
                                      ? (id == 'resumen'
                                            ? 'Creando…'
                                            : 'Un momento…')
                                      : id == 'resumen'
                                      ? 'Crear artículo'
                                      : 'Siguiente',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _pregunta(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      t,
      style: const TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: _Fm.tinta,
      ),
    ),
  );
  Widget _ayuda(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(t, style: const TextStyle(color: _Fm.suave)),
  );

  /// Botón grande de opción (aas-op).
  Widget _op(
    IconData ico,
    String titulo, {
    String sub = '',
    bool sel = false,
    String der = '',
    VoidCallback? alTocar,
    Key? key,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: sel ? const Color(0xFFEFF6FF) : Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: alTocar,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: sel ? const Color(0xFF3B82F6) : _Fm.borde,
              width: sel ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(ico, color: sel ? const Color(0xFF2563EB) : _Fm.navy1),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: _Fm.tinta,
                      ),
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: _Fm.suave,
                        ),
                      ),
                  ],
                ),
              ),
              if (der.isNotEmpty)
                Text(
                  der,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _Fm.navy1,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _elegido(String t, String negrita, String resto) => Container(
    margin: const EdgeInsets.only(top: 10, bottom: 6),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xFFF0FDF4),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0xFFBBF7D0)),
    ),
    child: Row(
      children: [
        const Icon(Icons.check_circle, color: Color(0xFF16A34A)),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '$t '),
                TextSpan(
                  text: negrita,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (resto.isNotEmpty) TextSpan(text: '\n$resto'),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _campo(
    TextEditingController c, {
    String etiqueta = '',
    String pista = '',
    bool numero = false,
    bool mayus = false,
    int max = 255,
    String prefijo = '',
    Key? key,
    ValueChanged<String>? alCambiar,
    ValueChanged<String>? alEnter,
    bool foco = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      key: key,
      controller: c,
      autofocus: foco,
      maxLength: max,
      keyboardType: numero
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      textCapitalization: mayus
          ? TextCapitalization.characters
          : TextCapitalization.sentences,
      onChanged: alCambiar,
      onSubmitted: alEnter ?? (_) => _siguiente(),
      decoration: InputDecoration(
        labelText: etiqueta.isEmpty ? null : etiqueta,
        hintText: pista,
        counterText: '',
        prefixText: prefijo.isEmpty ? null : '$prefijo ',
      ),
    ),
  );

  List<Widget> _inicio() => [
    _pregunta('¿Cómo quiere crear el artículo?'),
    _ayuda('Toque una de las dos opciones.'),
    _op(
      Icons.file_copy_outlined,
      'Crear nuevo artículo basado en un producto similar',
      sub: 'Se copia todo del parecido. Solo le pedimos el nombre, el costo y el precio.',
      key: const Key('mx013-similar'),
      alTocar: () => _elegirModo('similar'),
    ),
    _op(
      Icons.add_circle_outline,
      'Crear desde cero',
      sub: 'Le vamos preguntando cada dato, uno por uno.',
      key: const Key('mx013-cero'),
      alTocar: () => _elegirModo('cero'),
    ),
  ];

  List<Widget> _listo() => [
    const SizedBox(height: 30),
    const Icon(Icons.check_circle, size: 72, color: Color(0xFF16A34A)),
    const SizedBox(height: 10),
    const Text(
      '¡Listo!',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: 6),
    Text(
      'Se creó el artículo\n${_creado!.$2}',
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 16),
    ),
    const SizedBox(height: 10),
    Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFFEFF6FF),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          'Código ${_creado!.$1}',
          style: const TextStyle(fontWeight: FontWeight.w700, color: _Fm.navy1),
        ),
      ),
    ),
    const SizedBox(height: 14),
    const Text(
      'Al tocar «Continuar» queda buscado, listo para agregarlo a la venta.',
      textAlign: TextAlign.center,
      style: TextStyle(color: _Fm.suave),
    ),
  ];

  List<Widget> _buscador(
    TextEditingController c,
    String pista,
    VoidCallback buscar, {
    required Key key,
    ValueChanged<String>? alCambiar,
  }) => [
    Row(
      children: [
        Expanded(
          child: TextField(
            key: key,
            controller: c,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => buscar(),
            onChanged: alCambiar,
            decoration: InputDecoration(
              hintText: pista,
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filled(onPressed: buscar, icon: const Icon(Icons.search)),
      ],
    ),
    if (_buscando)
      const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      ),
  ];

  List<Widget> _elegirTexto(
    TextEditingController c,
    List<String> lista,
    String pregunta,
    String ayuda,
    String campo,
  ) {
    final q = c.text.trim().toUpperCase();
    final coincide = lista
        .where((x) => q.isEmpty || x.toUpperCase().contains(q))
        .take(60)
        .toList();
    final exacta = lista.any((x) => x.toUpperCase() == q);
    return [
      _pregunta(pregunta),
      _ayuda(ayuda),
      _campo(
        c,
        pista: 'Escriba para buscar…',
        mayus: true,
        max: 60,
        key: Key('mx013-$campo'),
        foco: lista.isEmpty,
        alCambiar: (_) => setState(() => _error = ''),
      ),
      if (q.isNotEmpty && !exacta)
        _op(
          Icons.add_circle_outline,
          'Usar «$q»',
          sub: 'Es nueva: queda creada con este artículo.',
          sel: true,
          alTocar: () => setState(() => c.text = q),
        ),
      for (final x in coincide)
        _op(
          Icons.sell_outlined,
          x,
          sel: x.toUpperCase() == q,
          alTocar: () => setState(() {
            c.text = x;
            _error = '';
          }),
        ),
      if (coincide.isEmpty && q.isEmpty)
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Todavía no hay ninguna. Escriba el nombre arriba.',
            style: TextStyle(color: _Fm.suave),
          ),
        ),
    ];
  }

  List<Widget> _paso(String id) {
    final d = _d!;
    switch (id) {
      case 'similar':
        final s = _similar?['data'] as Map?;
        return [
          _pregunta('¿A cuál producto se parece?'),
          _ayuda(
            'Escriba el nombre o el código de un artículo parecido y tóquelo en la lista.',
          ),
          ..._buscador(
            _simQ,
            'Buscar…',
            _buscarSimilar,
            key: const Key('mx013-simq'),
            alCambiar: (_) {
              _espera?.cancel();
              _espera = Timer(
                const Duration(milliseconds: 400),
                _buscarSimilar,
              );
            },
          ),
          if (s != null)
            _elegido(
              'Se va a copiar de:',
              _t(s['Descripcion']),
              'Código ${_t(s['Cod_Articulo'])}',
            ),
          if (_simRes != null && _simRes!.isEmpty && !_buscando)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'No se encontró ninguno con «${_simQ.text.trim()}». Pruebe con otra palabra.',
                style: const TextStyle(color: _Fm.suave),
              ),
            ),
          for (final a in _simRes ?? const <Map<String, dynamic>>[])
            _op(
              Icons.inventory_2_outlined,
              _t(a['ArticuloNombre']),
              sub: 'Código ${_t(a['ArticuloCodigo'])}',
              key: Key('mx013-sim-${_t(a['ArticuloCodigo'])}'),
              alTocar: () => _elegirSimilar(_t(a['ArticuloCodigo'])),
            ),
        ];
      case 'codigo':
        return [
          _pregunta('¿Qué código le ponemos?'),
          _ayuda('El código es el número con el que se busca el artículo.'),
          _op(
            Icons.auto_fix_high,
            'Automático',
            sub: 'El sistema le pone el siguiente número libre. Es lo más fácil.',
            sel: _codigoModo == 'auto',
            key: const Key('mx013-cod-auto'),
            alTocar: () => setState(() {
              _codigoModo = 'auto';
              _error = '';
            }),
          ),
          _op(
            Icons.edit_outlined,
            'Yo lo escribo',
            sub: 'Por ejemplo, el número que trae el producto en el código de barras.',
            sel: _codigoModo == 'manual',
            key: const Key('mx013-cod-manual'),
            alTocar: () => setState(() {
              _codigoModo = 'manual';
              _error = '';
            }),
          ),
          if (_codigoModo == 'manual')
            _campo(
              _codigo,
              etiqueta: 'Escriba el código',
              max: 15,
              key: const Key('mx013-codigo'),
              foco: true,
            ),
        ];
      case 'nombre':
        return [
          _pregunta('¿Cómo se llama el artículo?'),
          _ayuda(
            _modo == 'similar'
                ? 'Le dejamos el nombre del parecido para que lo cambie.'
                : 'Escriba el nombre como quiere que salga en la factura.',
          ),
          _campo(
            _nombre,
            pista: 'Ej: Martillo de uña 16 onzas',
            mayus: d['nombre_mayuscula'] == true,
            key: const Key('mx013-nombre'),
            foco: true,
          ),
        ];
      case 'categoria':
        return _elegirTexto(
          _categoria,
          [for (final c in (d['categorias'] as List? ?? const [])) '$c'],
          '¿En qué categoría va?',
          d['categoria_solo_lista'] == true
              ? 'Toque una de la lista.'
              : 'Toque una de la lista. Si no está, escríbala y queda creada.',
          'categoria',
        );
      case 'subcategoria':
        final cat = _categoria.text.trim().toUpperCase();
        return _elegirTexto(
          _subcategoria,
          [
            for (final s in (d['subcategorias'] as List? ?? const []))
              if (s is Map && _t(s['cat']).toUpperCase() == cat) _t(s['sub']),
          ],
          '¿Y la subcategoría?',
          'Es la división dentro de «$cat». ${d['categoria_solo_lista'] == true ? 'Toque una de la lista.' : 'Toque una, o escriba una nueva.'}',
          'subcategoria',
        );
      case 'cabys':
        final oblig = d['requiere_cabys_actividad'] == true;
        return [
          _pregunta('Código CABYS de Hacienda'),
          _ayuda(
            'Es el código con el que Hacienda clasifica el producto. Búsquelo por una palabra y toque el que corresponda${oblig ? '.' : ', o siga sin él.'}',
          ),
          ..._buscador(
            _cabQ,
            'Ej: martillo',
            _buscarCabys,
            key: const Key('mx013-cabq'),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            key: const Key('mx013-cabys-ia'),
            onPressed: _iaBuscando ? null : _cabysIA,
            icon: _iaBuscando
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: Text(
              _iaBuscando
                  ? 'Buscando, un momento…'
                  : 'Que el sistema lo busque por mí',
            ),
          ),
          if (_cabys.isNotEmpty)
            _elegido(
              'CABYS elegido:',
              _cabys,
              '$_cabysNombre${_cabysImpuesto != null ? ' · IVA ${fmt(_cabysImpuesto!, 0)}%' : ''}',
            ),
          if (_cabRes != null && _cabRes!.isEmpty && !_buscando)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'No apareció nada con «${_cabQ.text.trim()}». Pruebe con otra palabra, más general.',
                style: const TextStyle(color: _Fm.suave),
              ),
            ),
          for (final c in _cabRes ?? const <Map<String, dynamic>>[])
            _op(
              Icons.qr_code_2,
              _t(c['nombre']),
              sub: _t(c['codigo']),
              der: 'IVA ${fmt(_n(c['impuesto']), 0)}%',
              key: Key('mx013-cab-${_t(c['codigo'])}'),
              alTocar: () =>
                  _ponerCabys(c['codigo'], c['nombre'], c['impuesto']),
            ),
        ];
      case 'tipo':
        return [
          _pregunta('¿Es un producto o un servicio?'),
          _ayuda(
            'Un producto se tiene en bodega y se cuenta. Un servicio no maneja existencias.',
          ),
          for (final n in _lista('naturalezas'))
            _op(
              _t(n['Cod']) == '2'
                  ? Icons.build_outlined
                  : Icons.inventory_2_outlined,
              _t(n['Nom']),
              sel: _t(n['Cod']) == _naturaleza,
              key: Key('mx013-nat-${_t(n['Cod'])}'),
              alTocar: () => setState(() {
                _naturaleza = _t(n['Cod']);
                _error = '';
              }),
            ),
        ];
      case 'iva':
        return [
          _pregunta('¿Qué IVA paga?'),
          _ayuda(
            _cabysImpuesto != null
                ? 'Ya le marcamos el que indica Hacienda para ese CABYS (${fmt(_cabysImpuesto!, 0)}%). Cámbielo solo si está seguro.'
                : 'Lo más común es el 13%.',
          ),
          for (final t in _lista('tarifas'))
            _op(
              Icons.percent,
              _t(t['Nom']),
              der: '${fmt(_n(t['Porcentaje']), 0)}%',
              sel: _t(t['Cod']) == _tarifa,
              key: Key('mx013-iva-${_t(t['Cod'])}'),
              alTocar: () => setState(() {
                _tarifa = _t(t['Cod']);
                _error = '';
              }),
            ),
        ];
      case 'actividad':
        return [
          _pregunta('¿Con cuál actividad económica se vende?'),
          _ayuda(
            'Su empresa tiene varias inscritas en Hacienda. Ya le marcamos la principal.',
          ),
          for (final a in _lista('actividades'))
            _op(
              Icons.work_outline,
              _t(a['Nom']),
              sel: _t(a['Cod']) == _actividad,
              alTocar: () => setState(() {
                _actividad = _t(a['Cod']);
                _error = '';
              }),
            ),
        ];
      case 'precio':
        final nv = _niveles;
        final iva = _ivaPct;
        final principal = nv.isEmpty ? null : nv.first;
        return [
          _pregunta('Costo y precio'),
          _ayuda(
            _modo == 'similar'
                ? 'Son los del producto parecido. Cámbielos por los de este artículo.'
                : 'Si todavía no sabe el costo, déjelo en blanco.',
          ),
          _campo(
            _costo,
            etiqueta: '¿Cuánto le cuesta a usted? (sin IVA)',
            pista: '0.00',
            numero: true,
            prefijo: _monedaArticulo,
            key: const Key('mx013-costo'),
            alCambiar: (_) => setState(() {}),
          ),
          if (principal != null) ...[
            _campo(
              _precio(principal.$1),
              etiqueta:
                  '¿En cuánto lo vende? (precio final${iva > 0 ? ', con el IVA incluido' : ''})',
              pista: '0.00',
              numero: true,
              prefijo: principal.$2,
              key: const Key('mx013-precio'),
              alCambiar: (_) => setState(() {}),
            ),
            _calc(principal, iva),
          ],
          if (nv.length > 1) ...[
            const Divider(height: 24),
            const Text(
              'Otros precios (no es obligatorio)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            _ayuda(
              'Su empresa maneja ${nv.length} listas de precio. ${_modo == 'similar' ? 'Las que deje vacías guardan la misma diferencia que tenían en el producto parecido.' : 'Las que deje vacías quedan igual al precio de arriba.'}',
            ),
            for (final x in nv.skip(1))
              _campo(
                _precio(x.$1),
                etiqueta: 'Precio ${x.$1} (P${x.$1})',
                pista: _modo == 'similar'
                    ? 'como el parecido'
                    : 'igual al de arriba',
                numero: true,
                prefijo: x.$2,
              ),
          ],
        ];
      case 'resumen':
        final (campos, costo, precios) = _armar();
        final tarifa = _lista('tarifas')
            .where((t) => _t(t['Cod']) == campos['CodTarifaImpuesto']);
        final nat = _lista('naturalezas')
            .where((n) => _t(n['Cod']) == campos['Cod_NaturalezaArticulo']);
        final act = _lista('actividades')
            .where((a) => _t(a['Cod']) == campos['ActividadEconomica']);
        final s = _similar?['data'] as Map?;
        Widget fila(String k, String v) => v.isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 110,
                      child: Text(k, style: const TextStyle(color: _Fm.suave)),
                    ),
                    Expanded(
                      child: Text(
                        v,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              );
        return [
          _pregunta('Revise antes de crear'),
          _ayuda('Si algo está mal, toque «Atrás» para corregirlo.'),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _Fm.borde),
            ),
            child: Column(
              children: [
                fila(
                  'Código',
                  _codigoModo == 'auto' ? 'Automático' : _codigo.text.trim(),
                ),
                fila(
                  'Nombre',
                  d['nombre_mayuscula'] == true
                      ? _nombre.text.trim().toUpperCase()
                      : _nombre.text.trim(),
                ),
                if (s != null)
                  fila(
                    'Copiado de',
                    '${_t(s['Cod_Articulo'])} · ${_t(s['Descripcion'])}',
                  ),
                fila('Categoría', campos['Categoria'] ?? ''),
                fila('Subcategoría', campos['SubCategoria'] ?? ''),
                fila(
                  'CABYS',
                  (campos['CodigoCabys'] ?? '').isNotEmpty
                      ? '${campos['CodigoCabys']}${_cabysNombre.isNotEmpty ? ' · $_cabysNombre' : ''}'
                      : (_modo == 'cero' ? 'Sin CABYS' : ''),
                ),
                fila('Tipo', nat.isEmpty ? '' : _t(nat.first['Nom'])),
                fila(
                  'IVA',
                  tarifa.isEmpty
                      ? '${fmt(_ivaPct, 0)}%'
                      : _t(tarifa.first['Nom']),
                ),
                fila(
                  'Actividad',
                  act.isEmpty
                      ? (campos['ActividadEconomica'] ?? '')
                      : _t(act.first['Nom']),
                ),
                fila('Costo', '$_monedaArticulo ${fmt(costo)}'),
                for (final p in precios)
                  fila(
                    precios.length > 1
                        ? 'Precio ${p['NumeroPrecio']}'
                        : 'Precio de venta',
                    '${p['MonedaCodigo']} ${fmt(p['_neto'] as double)}${_ivaPct > 0 ? ' con IVA' : ''}',
                  ),
              ],
            ),
          ),
        ];
    }
    return const [];
  }

  /// «Sin IVA: … · Ganancia: … (N %)» o el aviso de bajo el costo (pintarCalc de la web).
  Widget _calc((int, String, Map<String, dynamic>?) p, double iva) {
    final costo = _monto(_costo.text.trim());
    final neto = _monto(_precio(p.$1).text.trim());
    if (neto == null || neto.isNaN || neto <= 0) return const SizedBox.shrink();
    final base = neto / (1 + iva / 100);
    var t = iva > 0 ? 'Sin IVA: ${fmt(base)}' : '';
    var mal = false;
    if (costo != null && !costo.isNaN && costo > 0 && p.$2 == _monedaArticulo) {
      if (base + 0.005 < costo) {
        mal = true;
        t = 'Ojo: ese precio queda por debajo del costo.';
      } else {
        t +=
            '${t.isEmpty ? '' : ' · '}Ganancia: ${fmt(_r(base - costo))} (${fmt(_r((base / costo - 1) * 100, 1), 1)}%)';
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        t,
        key: const Key('mx013-calc'),
        style: TextStyle(
          color: mal ? Marca.rojo : const Color(0xFF047857),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
