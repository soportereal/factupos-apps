// FactuMóvil — Opciones (⋮) que faltaban (#3957, dueño 2-dic-2026: «seguí con Opciones y descuento general»).
// Réplica de components/factumovil/opciones y components/factumovil/cotizacion_descuento:
//   · Descuento general (MFM-DES): todas las líneas marcadas de entrada, % con atajos 3·5·10·15, 100 % = bonificación
//     (regalía, tipo 03 de la web). Gris sin permiso 004. Aplica con las MISMAS reglas que la barra de marcadas
//     (_descuentoLote: tope 023 y utilidad mínima 006 con clave de supervisor).
//   · Tipo de precio (MFM-TPR): P1…Pn a TODAS las líneas (_nivelLote; permiso 034 y los de cada lista).
//   · Bodega del documento (MFM-BOD, 9-dic, dueño «hacelos todos»): una bodega a TODAS las líneas (o a las marcadas) de
//     una vez — la misma regla que cambiarla línea por línea: permiso 033 y nada si la bodega está atada a la estación
//     (parámetro 251). La bodega de la estación se guarda como «vacía» (igual que MFM-EDIT).
//   · Mostrar en líneas: Código · Descuento · Precio (P) · Bodega · IVA · Utilidad (064) · Existencias (`falta`, ver
//     existencias_movil.dart). Se guarda en el equipo.
part of 'caja.dart';

const _fmVerClaves = [
  'codigo',
  'descuento',
  'precio',
  'bodega',
  'iva',
  'utilidad',
  'falta',
];
final Map<String, bool> _fmVer = {for (final k in _fmVerClaves) k: true};
bool _fmVerCargado = false;

extension _OpcionesMovil on _EstadoCaja {
  bool _fmVerPref(String k) => _fmVer[k] ?? true;

  /// Lee las preferencias de vista del equipo (una vez por sesión).
  void _fmVerCargar() {
    if (_fmVerCargado) return;
    _fmVerCargado = true;
    _fmImagenesLeer(widget.almacen, widget.config.empresa);
    widget.almacen
        .leerTabla(widget.config.empresa, 'fm_ver')
        .then((v) {
          if (v is! Map) return;
          for (final k in _fmVerClaves) {
            if (v[k] is bool) _fmVer[k] = v[k] as bool;
          }
          if (mounted) _cambio();
        })
        .catchError((_) {});
  }

  void _fmVerPoner(String k, bool on) {
    _fmVer[k] = on;
    _cambio();
    widget.almacen
        .guardarTabla(widget.config.empresa, 'fm_ver', Map.of(_fmVer))
        .catchError((_) {});
  }

  Widget _fmMostrarEnLineas(void Function(void Function()) poner) {
    // Como fichas que se marcan (dueño 6-dic: los interruptores gastaban un renglón cada uno).
    Widget sw(String k, String t, {bool puede = true, String? tip}) => Tooltip(
      message: puede ? '' : (tip ?? ''),
      child: FilterChip(
        key: Key('ver-$k'),
        label: Text(t, style: const TextStyle(fontSize: 13)),
        selected: puede && _fmVerPref(k),
        showCheckmark: true,
        visualDensity: VisualDensity.compact,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(3)),
        ),
        onSelected: puede ? (v) => poner(() => _fmVerPoner(k, v)) : null,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          sw('codigo', 'Código'),
          sw('descuento', 'Descuento'),
          sw('precio', 'Lista de precio'),
          sw('bodega', 'Bodega'),
          sw('iva', 'IVA'),
          sw(
            'utilidad',
            'Utilidad',
            puede: doc.tienePermiso('064'),
            tip: 'Requiere permiso de utilidad (064)',
          ),
          sw('falta', 'Existencias'),
        ],
      ),
    );
  }

  // ═══ Bodega a todo el documento (MFM-BOD) ═══
  /// MFM-MON · Cambiar moneda (Opciones de FactuMóvil web → cotizacion_moneda_cambiar.php): CRC ↔ USD con el tipo de
  /// cambio de venta más reciente del equipo. Convierte precio y costo de todas las líneas (Documento.cambiarMoneda).
  Future<void> _fmCambiarMoneda() async {
    final tc = widget.datos.tipoCambio('USD');
    final actual = doc.moneda;
    final nueva = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Expanded(child: Text('Cambiar moneda')),
            SizedBox(width: 8),
            Text('MFM-MON', style: TextStyle(fontSize: 10, color: _Fm.suave)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'La venta está en $actual',
              style: const TextStyle(color: _Fm.suave),
            ),
            for (final (cod, det) in [
              ('CRC', 'Moneda nacional'),
              (
                'USD',
                tc > 1
                    ? 'Dólares · TC ${fmt(tc)}'
                    : 'Dólares · sin tipo de cambio',
              ),
            ])
              ListTile(
                key: Key('mfm-mon-$cod'),
                leading: Icon(
                  cod == actual
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: _Fm.navy1,
                ),
                title: Text(
                  cod,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(det),
                onTap: () => Navigator.pop(ctx, cod),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
    if (nueva == null || nueva == actual || !mounted) return;
    if (doc.lineas.isNotEmpty &&
        !await confirmar(
          context,
          'Cambiar moneda',
          '¿Cambiar la moneda de $actual a $nueva? Se convertirán el precio y el costo de todas las líneas con el '
              'tipo de cambio del día.\n\nATENCIÓN: cada conversión puede perder decimales. Si pasa de una moneda a '
              'otra y luego regresa, los montos pueden no quedar exactamente iguales a los originales.',
          'Cambiar',
        )) {
      return;
    }
    if (!mounted) return;
    var motivo = '';
    _cambio(() => motivo = doc.cambiarMoneda(nueva));
    if (motivo.isNotEmpty) return _aviso(motivo, error: true);
    _aviso(
      nueva == 'CRC'
          ? 'Moneda cambiada a CRC'
          : 'Moneda cambiada a $nueva (TC ${fmt(doc.tipoCambio)})',
    );
  }

  Future<void> _fmBodegaTodas() async {
    if (doc.lineas.isEmpty) return _aviso('No hay líneas');
    final bodegas = widget.datos.bodegas;
    if (bodegas.isEmpty) return _aviso('Este equipo no tiene bodegas');
    if (widget.datos.bodegaAtadaEstacion) {
      return _aviso(
        'La bodega está atada a la estación (parámetro 251): no se cambia.',
        error: true,
      );
    }
    if (!doc.tienePermiso('033')) {
      return _aviso('Sin permiso para cambiar la bodega (033)', error: true);
    }
    final marcadas = _marcadas.where((i) => i < doc.lineas.length).toList();
    final indices = marcadas.isEmpty
        ? List.generate(doc.lineas.length, (i) => i)
        : marcadas;
    final actuales = {for (final i in indices) doc.bodegaDe(doc.lineas[i])};
    final b = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Expanded(child: Text('Bodega del documento')),
            SizedBox(width: 8),
            Text('MFM-BOD', style: TextStyle(fontSize: 10, color: _Fm.suave)),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                marcadas.isEmpty
                    ? 'Aplica a todas las líneas (${indices.length})'
                    : 'Aplica a las ${indices.length} líneas marcadas',
                style: const TextStyle(color: _Fm.suave),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final x in bodegas)
                      ListTile(
                        key: Key('mfm-bod-${x['codigo']}'),
                        dense: true,
                        leading: Icon(
                          actuales.length == 1 &&
                                  actuales.first == '${x['codigo']}'
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: _Fm.navy1,
                        ),
                        title: Text(
                          widget.datos.nombreBodega('${x['codigo']}'),
                        ),
                        subtitle:
                            '${x['codigo']}' ==
                                '${widget.datos.estacion['bodega'] ?? ''}'
                                    .trim()
                            ? const Text('Bodega de la estación')
                            : null,
                        onTap: () => Navigator.pop(ctx, '${x['codigo']}'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
    if (b == null || !mounted) return;
    final est = '${widget.datos.estacion['bodega'] ?? ''}'.trim();
    var n = 0;
    _cambio(() {
      for (final i in indices) {
        final l = doc.lineas[i];
        if (doc.bodegaDe(l) == b) continue;
        l.bodega = b == est ? '' : b;
        n++;
      }
    });
    _aviso(
      n == 0
          ? 'Esas líneas ya estaban en esa bodega'
          : 'Bodega ${widget.datos.nombreBodega(b)} en $n ${n == 1 ? 'línea' : 'líneas'}',
    );
  }

  // ═══ Tipo de precio a todo el documento ═══
  Future<void> _fmTipoPrecio() async {
    if (doc.lineas.isEmpty) return _aviso('No hay líneas');
    if (!doc.tienePermiso('034')) {
      return _aviso(
        'Sin permiso para cambiar tipo de precio (034)',
        error: true,
      );
    }
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Expanded(child: Text('Cambiar tipo de precio')),
            SizedBox(width: 8),
            Text('MFM-TPR', style: TextStyle(fontSize: 10, color: _Fm.suave)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Aplica a todas las líneas',
              style: TextStyle(color: _Fm.suave),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in widget.datos.nivelesPrecio)
                  SizedBox(
                    width: 56,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, p),
                      child: Text('P$p'),
                    ),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
    if (n == null) return;
    _conTodas(() => _nivelLote(n));
  }

  /// Corre una acción de la barra de marcadas sobre TODAS las líneas (o las de [indices]) y deja las marcas como estaban.
  Future<void> _conTodas(
    FutureOr<void> Function() f, [
    Iterable<int>? indices,
  ]) async {
    final antes = Set.of(_marcadas);
    _marcadas
      ..clear()
      ..addAll(indices ?? List.generate(doc.lineas.length, (i) => i));
    try {
      await f();
    } finally {
      _marcadas
        ..clear()
        ..addAll(antes.where((i) => i < doc.lineas.length));
      _cambio();
    }
  }

  // ═══ Descuento general (MFM-DES) ═══
  Future<void> _fmDescuentoGeneral() async {
    if (doc.lineas.isEmpty) return _aviso('No hay líneas en el documento');
    if (!doc.tienePermiso('004')) {
      return _aviso('Sin permiso para aplicar descuentos (004)', error: true);
    }
    final r = await _fmDialogoDescuento();
    if (r == null) return;
    final (pct, sel) = r;
    if ((pct - 100).abs() < 0.001) {
      await _fmBonificar(sel);
    } else {
      await _conTodas(() => _descuentoLote(pct), sel);
    }
  }

  /// 100 % = bonificación (regalía), como el tipo 03 de la web. Mismas validaciones de la línea.
  Future<void> _fmBonificar(List<int> sel) async {
    var ok = 0;
    final fallos = <String>[];
    for (final i in sel) {
      final l = doc.lineas[i];
      final c = CambiosLinea(
        cantidad: l.cantidad,
        precio: l.precio,
        modo: 'pct',
        valor: 100,
        bonificacion: true,
        montoConfirmado: true,
      );
      final v = doc.validarLinea(l, c, const {});
      if (v.ok) {
        doc.aplicarLinea(l, c, const {});
        ok++;
      } else {
        fallos.add(
          '${l.codigo} ${l.nombre}: ${v.error.isNotEmpty ? v.error : v.motivo}',
        );
      }
    }
    _cambio();
    _aviso(
      [
        if (ok > 0)
          'Bonificación aplicada a $ok ${ok == 1 ? 'línea' : 'líneas'}',
        if (fallos.isNotEmpty) 'No se aplicó: ${fallos.join(' · ')}',
      ].join(' — '),
      error: fallos.isNotEmpty,
    );
  }

  /// → (porcentaje, índices elegidos) o null.
  Future<(double, List<int>)?> _fmDialogoDescuento() {
    final pctCtl = TextEditingController();
    final sel = <int>{for (var i = 0; i < doc.lineas.length; i++) i};
    return showDialog<(double, List<int>)>(
      context: context,
      builder: (ctx) {
        String? err;
        return StatefulBuilder(
          builder: (ctx, poner) {
            final pct = double.tryParse(pctCtl.text.replaceAll(',', '.'));
            final bonif = pct != null && (pct - 100).abs() < 0.001;
            final todas = sel.length == doc.lineas.length;
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.percent, color: Color(0xFFB45309)),
                  SizedBox(width: 8),
                  Expanded(child: Text('Descuento general')),
                  Text(
                    'MFM-DES',
                    style: TextStyle(fontSize: 10, color: _Fm.suave),
                  ),
                ],
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: pctCtl,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Descuento %',
                        errorText: err,
                        helperText: bonif
                            ? '100 % = bonificación (regalía)'
                            : null,
                      ),
                      onChanged: (_) => poner(() => err = null),
                    ),
                    const SizedBox(height: 8),
                    // Atajos (#415): sin el 100 a propósito; tocar el mismo otra vez lo apaga.
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final p in const [3, 5, 10, 15])
                          ChoiceChip(
                            label: Text('$p%'),
                            selected: pct != null && (pct - p).abs() < 0.001,
                            onSelected: (_) => poner(() {
                              pctCtl.text =
                                  pct != null && (pct - p).abs() < 0.001
                                  ? ''
                                  : '$p';
                              err = null;
                            }),
                          ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => poner(() {
                          if (todas) {
                            sel.clear();
                          } else {
                            sel.addAll(
                              List.generate(doc.lineas.length, (i) => i),
                            );
                          }
                        }),
                        child: Text(
                          todas ? 'Quitar todas' : 'Seleccionar todas',
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (var i = 0; i < doc.lineas.length; i++)
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: sel.contains(i),
                              onChanged: (v) => poner(
                                () => v == true ? sel.add(i) : sel.remove(i),
                              ),
                              title: Text(
                                doc.lineas[i].nombre.isNotEmpty
                                    ? doc.lineas[i].nombre
                                    : doc.lineas[i].codigo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                'Cant ${fmt(doc.lineas[i].cantidad, doc.lineas[i].fraccionable != 0 ? 2 : 0)} · Desc actual ${fmt(doc.lineas[i].descuento, 0)}%',
                              ),
                            ),
                        ],
                      ),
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
                  onPressed: () {
                    if (pct == null || pct <= 0 || pct > 100) {
                      poner(() => err = 'Escriba un porcentaje de 0 a 100');
                      return;
                    }
                    if (sel.isEmpty) {
                      poner(() => err = 'Elija al menos una línea');
                      return;
                    }
                    Navigator.pop(ctx, (pct, sel.toList()..sort()));
                  },
                  child: const Text('Aplicar'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(
      () => Future<void>.delayed(const Duration(seconds: 1), pctCtl.dispose),
    );
  }
}
