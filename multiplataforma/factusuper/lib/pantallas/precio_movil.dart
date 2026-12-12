// FactuMóvil — «Editar precio en artículos» MFM-PREC (#3957) = components/factumovil/articulo_precio de la web.
// Cambia el PRECIO DE CATÁLOGO (ArticuloPrecios, SIN IVA) del artículo en un nivel; NO toca la línea del documento.
// Se abre desde Editar línea (MFM-EDIT) cuando el cajero CAMBIÓ el precio oficial, precargado con ese precio.
// Servidor: apis/shared/venta/factusuper/articulo_precio_paso.php (obtener / actualizar) → los MISMOS archivos de la web
// (permiso 411, actualizar + redondear + sincronizar). Necesita internet: el catálogo es del servidor.
part of 'caja.dart';

extension _PrecioMovil on _EstadoCaja {
  Future<void> _fmPrecioCatalogo(
    String codigo,
    int nivel,
    double precio,
  ) async {
    const ruta = '/apis/shared/venta/factusuper/articulo_precio_paso.php';
    final j = await _fmPost('$ruta?paso=obtener', {
      'codigo': codigo,
      'nivel': nivel,
    }, 'Cargando precio…');
    if (j == null || !mounted) return;
    final art = (j['articulo'] as Map?) ?? const {};
    final pr = (j['precio'] as Map?) ?? const {};
    final moneda = _fmT(pr['moneda']);
    final catalogo = redondear(double.tryParse('${pr['precio'] ?? 0}') ?? 0, 2);
    // El precio de la línea va en la moneda de la venta: solo se precarga si el catálogo está en esa misma moneda.
    final enColones = (moneda.isEmpty ? 'CRC' : moneda) == doc.moneda;
    final nuevo = await _fmDialogoPrecio(
      codigo: codigo,
      nombre: _fmT(art['nombre']).isEmpty ? 'Artículo' : _fmT(art['nombre']),
      nivel: int.tryParse('${pr['nivel'] ?? nivel}') ?? nivel,
      iva: double.tryParse('${art['iva'] ?? 0}') ?? 0,
      moneda: moneda,
      catalogo: catalogo,
      precarga: enColones && precio > 0 ? redondear(precio, 2) : catalogo,
      puedeEditar: j['puede_editar'] == true,
    );
    if (nuevo == null || !mounted) return;
    final r = await _fmPost('$ruta?paso=actualizar', {
      'codigo': codigo,
      'nivel': nivel,
      'precio': nuevo,
    }, 'Guardando precio…');
    if (r == null || !mounted) return;
    final fin = double.tryParse('${r['precio_final'] ?? nuevo}') ?? nuevo;
    // La copia del equipo queda al día (la próxima sincronización la trae igual).
    for (final p in widget.datos.precios(codigo)) {
      if ((num.tryParse('${p['numero']}') ?? 0).toInt() == nivel) {
        p['precio'] = fin;
      }
    }
    _aviso(
      'Precio P$nivel actualizado en artículos: ${fmt(fin, 2)}'
      '${(fin - nuevo).abs() > 0.004 ? ' (redondeado)' : ''}',
    );
  }

  /// MFM-PREC: precio SIN IVA (el que se guarda) y NETO con IVA (ayuda) enlazados. Sin 411: todo en gris.
  Future<double?> _fmDialogoPrecio({
    required String codigo,
    required String nombre,
    required int nivel,
    required double iva,
    required String moneda,
    required double catalogo,
    required double precarga,
    required bool puedeEditar,
  }) {
    final factor = 1 + iva / 100;
    String n2(double v) => v > 0 ? redondear(v, 2).toStringAsFixed(2) : '';
    final sin = TextEditingController(text: n2(precarga));
    final con = TextEditingController(text: n2(precarga * factor));
    var error = '';
    final cambio = precarga > 0 && (precarga - catalogo).abs() > 0.004;
    Widget chip(String t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Marca.azulClaro,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        t,
        style: const TextStyle(color: Marca.azul, fontWeight: FontWeight.w700),
      ),
    );
    final r = showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          void guardar() {
            final v = leerMonto(sin.text);
            if (v.isNaN || !(v > 0)) {
              return set(() => error = 'El precio debe ser mayor a 0');
            }
            Navigator.pop(ctx, redondear(v, 2));
          }

          Widget campo(TextEditingController c, String t, bool esSin) =>
              Expanded(
                child: TextField(
                  controller: c,
                  enabled: puedeEditar,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: t),
                  onChanged: (x) {
                    final v = leerMonto(x);
                    final otro = esSin ? con : sin;
                    otro.text = v.isNaN || !(v > 0)
                        ? ''
                        : n2(esSin ? v * factor : v / factor);
                    if (error.isNotEmpty) set(() => error = '');
                  },
                  onSubmitted: (_) => guardar(),
                ),
              );

          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 24,
            ),
            title: tituloDialogo(
              'Editar precio en artículos',
              codigo: 'MFM-PREC',
              icono: Icons.sell_outlined,
            ),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$codigo · $nombre',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      chip('P$nivel'),
                      chip(
                        'IVA ${fmt(iva, iva == iva.roundToDouble() ? 0 : 2)}%',
                      ),
                      if (moneda.isNotEmpty) chip(moneda),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      campo(sin, 'Precio sin IVA', true),
                      const SizedBox(width: 12),
                      campo(con, 'Precio neto (con IVA)', false),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    !puedeEditar
                        ? 'No tiene permiso para editar artículos (411).'
                        : cambio
                        ? 'Actual en artículos: ${fmt(catalogo, 2)} sin IVA (${fmt(redondear(catalogo * factor, 2), 2)} neto). Guarda el precio nuevo en el catálogo.'
                        : 'Cambia el precio en el catálogo de artículos (no toca este documento).',
                    style: TextStyle(
                      color: puedeEditar ? Marca.tintaSuave : Marca.rojo,
                    ),
                  ),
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
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              if (puedeEditar)
                FilledButton.icon(
                  onPressed: guardar,
                  icon: const Icon(Icons.check),
                  label: const Text('Guardar'),
                )
              else
                Tooltip(
                  message: 'Sin permiso para editar artículos (411)',
                  child: FilledButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.check),
                    label: const Text('Guardar'),
                  ),
                ),
            ],
          );
        },
      ),
    );
    return r.whenComplete(
      () => Future.delayed(const Duration(seconds: 1), () {
        sin.dispose();
        con.dispose();
      }),
    );
  }
}
