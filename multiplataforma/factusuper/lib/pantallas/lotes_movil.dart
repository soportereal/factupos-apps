// FactuMóvil — LOTE de la línea (#3957, dueño 3-dic-2026: «Sí, hacelo así con internet»).
// Artículos con CONTROL DE LOTE (maestro IN-013) y parámetro 310 encendido: al agregarlos se elige el lote, como el modal
// de lote de la web (apis/shared/cotizacion/cotizacion_lotes_listar.php → acá por apis/shared/venta/factusuper/lotes_listar.php).
// 🔑 SOLO CON INTERNET: los lotes y lo que queda en cada uno viven en el servidor y cambian con cada venta. Sin conexión
//    (o sin elegir) la línea NO entra a la venta; si ya estaba, la venta no se procesa hasta que tenga su lote
//    (Documento.impedimento). El lote viaja en la línea y el servidor lo graba al armar la proforma
//    (factusuper_proforma_crear → cotizacion_lote_asignar); la revisión antes del cobro (MRE-001) revisa que alcance.
part of 'caja.dart';

const _rutaLotes = '/apis/shared/venta/factusuper/lotes_listar.php';

extension _LotesMovil on _EstadoCaja {
  /// ¿Esta línea pide lote y todavía no lo tiene?
  bool _fmFaltaLote(Linea l) =>
      doc.exigirLote && l.lote.isEmpty && widget.datos.llevaLote(l.codigo);

  /// Elige (o cambia) el lote de la línea. → true si la línea quedó con su lote (o el servidor dice que ya no lleva).
  Future<bool> _fmElegirLote(Linea l) async {
    final con = Conexion(
      llave: widget.config.llave,
      cajero: widget.cajero.usuario,
    );
    Map<String, dynamic> j;
    try {
      j = await con.post(_rutaLotes, {
        'articulo': l.codigo,
      }, espera: const Duration(seconds: 12));
    } catch (_) {
      _aviso(
        '«${l.nombre}» lleva lote y elegirlo necesita internet: sin conexión no se puede vender.',
        error: true,
      );
      return false;
    } finally {
      con.cerrar();
    }
    if (j['success'] != true) {
      _aviso(
        'No se pudieron consultar los lotes de «${l.nombre}»: ${j['error'] ?? ''}',
        error: true,
      );
      return false;
    }
    if (j['requiere_lote'] == false) {
      // El maestro de lotes cambió desde la última descarga: ya no lleva.
      widget.datos.articulosLote.remove(l.codigo.trim().toUpperCase());
      return true;
    }
    final lotes = [
      for (final x in (j['lotes'] as List?) ?? const [])
        if (x is Map) Map<String, dynamic>.from(x),
    ];
    if (lotes.isEmpty) {
      _aviso(
        '«${l.nombre}» no tiene lotes con existencia: no se puede vender.',
        error: true,
      );
      return false;
    }
    if (!mounted) return false;
    final elegido = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => _DialogoLote(linea: l, lotes: lotes),
    );
    if (elegido == null) return l.lote.isNotEmpty;
    _cambio(() {
      l.lote = '${elegido['Lote'] ?? ''}'.trim();
      final f = '${elegido['LoteFechaVence'] ?? ''}'.trim();
      l.loteFecha = f.length >= 10 ? f.substring(0, 10) : f;
    });
    return l.lote.isNotEmpty;
  }

  /// Chip de la línea: «L jul-21» (verde) o «Sin lote» (rojo). Tocarlo abre la elección.
  Widget? _fmChipLote(Linea l) {
    if (!doc.exigirLote || !widget.datos.llevaLote(l.codigo)) return null;
    final sin = l.lote.isEmpty;
    return GestureDetector(
      key: Key('fm-lote-${l.codigo}'),
      onTap: () => _fmElegirLote(l),
      child: _fmChip(
        sin ? 'Sin lote' : 'L ${l.lote}',
        sin ? const Color(0xFFFEE2E2) : const Color(0xFFE0F2FE),
        sin ? const Color(0xFFDC2626) : const Color(0xFF0369A1),
        sin ? 58 : 72,
      ),
    );
  }
}

class _DialogoLote extends StatelessWidget {
  final Linea linea;
  final List<Map<String, dynamic>> lotes;
  const _DialogoLote({required this.linea, required this.lotes});

  static double _n(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  @override
  Widget build(BuildContext context) {
    final dec = linea.fraccionable != 0 ? 2 : 0;
    return AlertDialog(
      titlePadding: EdgeInsets.zero,
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      title: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [_Fm.navy1, _Fm.navy2]),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Row(
          children: [
            const Icon(Icons.qr_code_2, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Lote · ${linea.nombre}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 17),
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
        width: 440,
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Text(
                'Cantidad de la línea: ${fmt(linea.cantidad, dec)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _Fm.navy1,
                ),
              ),
            ),
            for (final x in lotes) _fila(context, x, dec),
          ],
        ),
      ),
    );
  }

  Widget _fila(BuildContext context, Map<String, dynamic> x, int dec) {
    final cant = _n(x['Cantidad']);
    final alcanza = cant >= linea.cantidad;
    final estado = '${x['estado'] ?? 'ok'}';
    final (fondo, tinta, texto) = switch (estado) {
      'vencido' => (const Color(0xFFFEE2E2), Marca.rojo, 'Vencido'),
      'proximo' => (const Color(0xFFFEF3C7), Marca.ambar, 'Vence pronto'),
      _ => (const Color(0xFFDCFCE7), Marca.verdeOscuro, 'Vigente'),
    };
    final actual = '${x['Lote']}'.trim() == linea.lote;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      color: actual ? const Color(0xFFE0F2FE) : null,
      child: ListTile(
        enabled: alcanza,
        onTap: alcanza ? () => Navigator.pop(context, x) : null,
        title: Text(
          'Lote ${x['Lote'] ?? ''}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          'Vence ${x['LoteFechaVenceFormato'] ?? '—'} · Disponible ${fmt(cant, dec)}'
          '${alcanza ? '' : ' · no alcanza'}',
        ),
        trailing: _fmEtiqueta(texto, fondo, tinta),
      ),
    );
  }
}
