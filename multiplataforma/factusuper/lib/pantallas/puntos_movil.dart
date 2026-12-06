// PUNTOS del cliente y CANJE como descuento (#3957, MFM-PTS). Réplica de la web (modules/factumovil «★ N puntos · Usar»
// → components/shared/ventas/puntos_canje, #3505): el cliente usa sus puntos como descuento, y cada línea toma como mucho
// lo que le falta para su descuento máximo sin bajar del costo + utilidad mínima (los niveles sin descuento no aceptan).
// 🔑 SOLO CON INTERNET: el saldo vive en el servidor y otra caja puede estar usándolo. El servidor calcula el tope y el
//    reparto con la MISMA lógica de la web (apis/shared/venta/factusuper/puntos_paso.php, sobre una proforma de paso que
//    borra). El canje viaja en cada línea (canjePuntos/canjeOtros); al procesar la venta el servidor lo anota y lo sella
//    con la factura (renglón CANJE en el estado de cuenta de puntos). La revisión antes del cobro mira que todavía alcance.
// 🔑 Si la venta cambia después de aplicar los puntos, no se cobra hasta revisarlos (Documento.puntosVencidos). Otro
//    cliente = el canje se quita solo (Documento.asignarCliente).
part of 'caja.dart';

const _rutaPuntos = '/apis/shared/venta/factusuper/puntos_paso.php';

double _ptsN(Object? v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? ''}'.trim()) ?? 0);

bool _ptsGenerico(String cod) =>
    const ['', 'SN', '0'].contains(cod.trim().toUpperCase());

extension _PuntosCaja on _EstadoCaja {
  /// Saldo del cliente para la barra «★ N puntos · Usar» (solo si tiene; sin internet no se muestra).
  Future<void> _ptsSaldoRevisar(String cod) async {
    _ptsSaldo = 0;
    if (_ptsGenerico(cod)) return;
    final con = Conexion(
      llave: widget.config.llave,
      cajero: widget.cajero.usuario,
    );
    try {
      final j = await con.post('$_rutaPuntos?paso=saldo', {
        'cliente': cod,
      }, espera: const Duration(seconds: 8));
      if (!mounted || '${doc.cliente['codigo'] ?? 'SN'}' != cod) return;
      if (j['success'] == true && j['habilitado'] == true) {
        _cambio(() => _ptsSaldo = _ptsN(j['saldo']).toInt());
      }
    } catch (_) {
      // sin internet: no hay barra
    } finally {
      con.cerrar();
    }
  }

  /// Lo que el servidor necesita para calcular: las líneas del paquete (SIN el canje), cliente, estación y usuario.
  Map<String, dynamic> _ptsVenta() {
    final pq = doc.paquete(
      pagos: const [],
      vuelto: 0,
      imprimir: false,
      transaccionId: 'puntos',
      cuando: DateTime.now(),
    );
    return {
      'cliente': pq['cliente'],
      'estacion': pq['estacion'],
      'usuario': pq['usuario'],
      'lineas': pq['lineas'],
    };
  }

  Future<Map<String, dynamic>?> _ptsPedir(
    String paso,
    Map<String, dynamic> cuerpo,
    String espera,
  ) async {
    final con = Conexion(
      llave: widget.config.llave,
      cajero: widget.cajero.usuario,
    );
    var abierto = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(espera)),
            ],
          ),
        ),
      ),
    ).whenComplete(() => abierto = false);
    try {
      return await con.post(
        '$_rutaPuntos?paso=$paso',
        cuerpo,
        espera: const Duration(seconds: 15),
      );
    } catch (_) {
      return null;
    } finally {
      con.cerrar();
      if (mounted && abierto) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  /// «Usar puntos» (MFM-PTS): ver saldo y tope, aplicar N puntos o quitar el canje.
  Future<void> _usarPuntos() async {
    if (doc.lineas.isEmpty) {
      return _aviso('Agregue productos antes de usar puntos', error: true);
    }
    final cod = '${doc.cliente['codigo'] ?? 'SN'}';
    if (_ptsGenerico(cod)) {
      return _aviso(
        'Elija un cliente: el cliente genérico no tiene puntos',
        error: true,
      );
    }
    // El servidor calcula sobre la venta SIN canje; si se cancela, se vuelve a poner (salvo que la venta haya cambiado).
    final vencido = doc.puntosVencidos;
    final antes = doc.puntosQuitar();
    final aplicadoPts = antes.fold<int>(
      0,
      (a, p) => a + _ptsN(p['puntos']).toInt(),
    );
    final aplicadoMonto = antes.fold<double>(
      0,
      (a, p) => a + _ptsN(p['descuentoMonto']) - _ptsN(p['otros']),
    );
    void volver() {
      if (antes.isNotEmpty && !vencido) doc.puntosAplicar(antes);
      _cambio(() {});
    }

    final venta = _ptsVenta();
    final d = await _ptsPedir('disponible', {
      'venta': venta,
    }, 'Consultando los puntos…');
    if (!mounted) return;
    if (d == null) {
      volver();
      return _aviso('Usar puntos necesita internet.', error: true);
    }
    if (d['success'] != true || d['habilitado'] == false || d['ok'] == false) {
      volver();
      return _aviso(
        d['habilitado'] == false
            ? 'El canje de puntos no está habilitado en esta empresa.'
            : '${d['motivo'] ?? d['error'] ?? 'No se pudieron consultar los puntos'}',
        error: true,
      );
    }
    _cambio(() => _ptsSaldo = _ptsN(d['saldo']).toInt());
    final r = await showDialog<int>(
      context: context,
      builder: (_) => _DialogoPuntos(
        saldo: _ptsN(d['saldo']).toInt(),
        valor: _ptsN(d['valor']),
        tope: _ptsN(d['tope']).toInt(),
        aplicadoPts: vencido ? 0 : aplicadoPts,
        aplicadoMonto: vencido ? 0 : aplicadoMonto,
        vencido: vencido && aplicadoPts > 0,
      ),
    );
    if (!mounted) return;
    if (r == null) {
      volver();
      if (vencido && aplicadoPts > 0) {
        _aviso('Se quitó el canje de puntos: la venta había cambiado.');
      }
      return;
    }
    if (r == 0) {
      _cambio(() {});
      return _aviso('Canje quitado: los puntos vuelven al saldo del cliente');
    }
    final p = await _ptsPedir('plan', {
      'venta': venta,
      'puntos': r,
    }, 'Aplicando puntos…');
    if (!mounted) return;
    if (p == null || p['success'] != true) {
      volver();
      return _aviso(
        p == null
            ? 'Usar puntos necesita internet.'
            : '${p['error'] ?? 'No se pudieron aplicar los puntos'}',
        error: true,
      );
    }
    final plan = [
      for (final x in (p['plan'] as List?) ?? const [])
        if (x is Map) Map<String, dynamic>.from(x),
    ];
    _cambio(() => doc.puntosAplicar(plan));
    _aviso(
      '${fmt(doc.puntosCanjeados, 0)} puntos: ₡${fmt(doc.puntosMonto)} de descuento',
    );
  }

  /// La barra de la web (.fm-pts-barra): solo si el cliente tiene puntos.
  Widget _fmPuntosBarra() {
    final usados = doc.puntosCanjeados;
    final vencido = doc.puntosVencidos;
    return Material(
      color: vencido ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7),
      child: InkWell(
        onTap: _usarPuntos,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            children: [
              Icon(
                Icons.stars,
                size: 18,
                color: vencido ? Marca.rojo : Marca.ambar,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: fmt(_ptsSaldo, 0),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const TextSpan(text: ' puntos'),
                      if (usados > 0)
                        TextSpan(
                          text: vencido
                              ? ' · la venta cambió: revisar'
                              : ' · usando ${fmt(usados, 0)} (₡${fmt(doc.puntosMonto)})',
                        ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              const Icon(Icons.card_giftcard, size: 16, color: _Fm.navy1),
              const SizedBox(width: 4),
              Text(
                usados > 0 ? 'Cambiar' : 'Usar',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _Fm.navy1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// MFM-PTS: saldo, valor del punto, lo que ya tiene aplicado y cuántos usar. → N puntos, 0 = quitar, null = cancelar.
class _DialogoPuntos extends StatefulWidget {
  final int saldo, tope, aplicadoPts;
  final double valor, aplicadoMonto;
  final bool vencido;
  const _DialogoPuntos({
    required this.saldo,
    required this.valor,
    required this.tope,
    required this.aplicadoPts,
    required this.aplicadoMonto,
    required this.vencido,
  });

  @override
  State<_DialogoPuntos> createState() => _EstadoDialogoPuntos();
}

class _EstadoDialogoPuntos extends State<_DialogoPuntos> {
  late final _cant = TextEditingController(
    text: widget.tope > 0 ? '${widget.tope}' : '',
  );
  String _error = '';

  @override
  void dispose() {
    _cant.dispose();
    super.dispose();
  }

  void _aplicar() {
    final n = int.tryParse(_cant.text.replaceAll(',', '').trim()) ?? 0;
    if (n < 1) {
      return setState(() => _error = 'Escriba cuántos puntos quiere usar');
    }
    if (n > widget.tope) {
      return setState(
        () => _error =
            'En esta venta se pueden usar como máximo ${fmt(widget.tope, 0)} puntos',
      );
    }
    Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) {
    Widget fila(String a, String b) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(a)),
          Text(b, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
    final hay = widget.tope > 0;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.stars, color: Marca.ambar),
          const SizedBox(width: 8),
          const Expanded(child: Text('Usar puntos')),
          _fmEtiqueta('MFM-PTS', const Color(0xFFE5E7EB), Colors.black54),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            fila('Saldo del cliente', '${fmt(widget.saldo, 0)} puntos'),
            fila('Valor de un punto', '₡${fmt(widget.valor)}'),
            fila('Máximo en esta venta', '${fmt(widget.tope, 0)} puntos'),
            if (widget.aplicadoPts > 0)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Ya tiene aplicados ${fmt(widget.aplicadoPts, 0)} puntos (₡${fmt(widget.aplicadoMonto)})',
                  style: const TextStyle(color: Marca.verdeOscuro),
                ),
              ),
            if (widget.vencido)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'La venta cambió después de usar puntos: el canje anterior se quitó. Vuelva a aplicarlos.',
                  style: TextStyle(color: Marca.rojo),
                ),
              ),
            const SizedBox(height: 10),
            if (hay)
              TextField(
                controller: _cant,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Puntos a usar',
                  border: const OutlineInputBorder(),
                  errorText: _error.isEmpty ? null : _error,
                ),
                onSubmitted: (_) => _aplicar(),
              )
            else
              Text(
                widget.saldo <= 0 ? 'El cliente no tiene puntos disponibles.' : 'Los productos de esta venta ya no admiten más descuento.',
                style: const TextStyle(color: Colors.black54),
              ),
            const SizedBox(height: 6),
            const Text(
              'Cada producto toma como mucho su descuento máximo, sin bajar del costo.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.aplicadoPts > 0)
          TextButton.icon(
            onPressed: () => Navigator.pop(context, 0),
            icon: const Icon(Icons.cancel_outlined),
            label: const Text('Quitar el canje'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        if (hay)
          FilledButton.icon(
            onPressed: _aplicar,
            icon: const Icon(Icons.check),
            label: const Text('Aplicar'),
          ),
      ],
    );
  }
}
