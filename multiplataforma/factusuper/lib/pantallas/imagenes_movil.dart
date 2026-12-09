// FactuMóvil — «Mostrar imágenes al buscar» (#3957, dueño 9-dic-2026: «hacelos todos»; web #2876: components/factumovil
// busqueda y categorias, fm_imagen_html / fm_imagen_ver).
//
// 🔑 La búsqueda es LOCAL (la copia del equipo), así que las fotos se piden aparte y solo de lo que se muestra:
//    apis/shared/venta/factusuper/articulo_imagenes.php (la misma función de la web, articulo_imagen_asignar). La foto
//    se baja de /img/<base>/articulos/… (pública) por el dominio que esté funcionando.
// 🔑 La casilla se recuerda en el equipo (como el localStorage `fm_mostrar_imagenes` de la web) y viene APAGADA.
//    Sin internet: ícono de caja, nunca una imagen rota.
part of 'caja.dart';

/// Lo que se sabe de las fotos (por sesión de la caja).
class _Imagenes {
  _Imagenes(this.llave, this.cajero);
  final String llave, cajero;
  static const _ruta = '/apis/shared/venta/factusuper/articulo_imagenes.php';

  /// codigo → ruta en el servidor ('' = no tiene foto).
  final Map<String, String> _rutas = {};
  final Set<String> _pidiendo = {};
  DateTime? _fallo;

  /// Dirección de la foto; '' = no tiene; null = todavía no se sabe.
  String? de(String codigo) {
    final r = _rutas[codigo];
    if (r == null || r.isEmpty) return r;
    return urlPublica(r);
  }

  /// Pide las que faltan. → true si trajo algo (para repintar).
  Future<bool> pedir(Iterable<String> codigos) async {
    final f = _fallo;
    if (f != null &&
        DateTime.now().difference(f) < existenciasEsperaTrasFalla) {
      return false;
    }
    final faltan = <String>{
      for (final c in codigos)
        if (c.isNotEmpty && !_pidiendo.contains(c) && !_rutas.containsKey(c)) c,
    }.toList();
    if (faltan.isEmpty) return false;
    _pidiendo.addAll(faltan);
    final con = Conexion(llave: llave, cajero: cajero);
    var algo = false;
    try {
      for (var i = 0; i < faltan.length; i += 200) {
        final tanda = faltan.sublist(i, (i + 200).clamp(0, faltan.length));
        final j = await con.post(_ruta, {
          'codigos': tanda,
        }, espera: const Duration(seconds: 8));
        final m = j['imagenes'];
        if (j['success'] != true) break;
        for (final c in tanda) {
          _rutas[c] = m is Map ? '${m[c] ?? ''}' : '';
          algo = true;
        }
      }
      _fallo = null;
    } catch (_) {
      _fallo = DateTime.now();
    } finally {
      _pidiendo.removeAll(faltan);
      con.cerrar();
    }
    return algo;
  }
}

/// Preferencia del equipo «Mostrar imágenes al buscar» (compartida por Buscar y Categorías).
bool _fmConImagenes = false;
bool _fmConImagenesLeida = false;

Future<void> _fmImagenesLeer(Almacen almacen, String empresa) async {
  if (_fmConImagenesLeida) return;
  _fmConImagenesLeida = true;
  try {
    final v = await almacen.leerTabla(empresa, 'fm_imagenes');
    if (v is Map && v['mostrar'] is bool) _fmConImagenes = v['mostrar'] as bool;
  } catch (_) {}
}

void _fmImagenesPoner(Almacen almacen, String empresa, bool on) {
  _fmConImagenes = on;
  almacen
      .guardarTabla(empresa, 'fm_imagenes', {'mostrar': on})
      .catchError((_) {});
}

/// La casilla, igual que la web.
Widget _fmCasillaImagenes({
  required bool valor,
  required ValueChanged<bool> alCambiar,
}) => InkWell(
  key: const Key('fm-mostrar-imagenes'),
  onTap: () => alCambiar(!valor),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Checkbox(
        value: valor,
        visualDensity: VisualDensity.compact,
        onChanged: (v) => alCambiar(v ?? false),
      ),
      const Text(
        'Mostrar imágenes al buscar',
        style: TextStyle(fontSize: 13, color: _Fm.tinta),
      ),
    ],
  ),
);

/// Miniatura del artículo (sin foto → ícono de caja). Tocarla la muestra en grande.
Widget _fmMiniatura(
  BuildContext context,
  _Imagenes img,
  String codigo,
  String nombre, {
  double lado = 56,
}) {
  final url = img.de(codigo);
  Widget vacia() => Container(
    width: lado,
    height: lado,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: const Color(0xFFF1F5F9),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: _Fm.borde),
    ),
    child: Icon(
      Icons.inventory_2_outlined,
      size: lado * 0.45,
      color: const Color(0xFF94A3B8),
    ),
  );
  if (url == null || url.isEmpty) return vacia();
  return GestureDetector(
    key: Key('fm-img-$codigo'),
    onTap: () => showDialog<void>(
      context: context,
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: Dialog(
          backgroundColor: Colors.black87,
          insetPadding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: InteractiveViewer(
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(30),
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white54,
                        size: 60,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  nombre,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        url,
        width: lado,
        height: lado,
        fit: BoxFit.cover,
        cacheWidth: (lado * 3).round(),
        errorBuilder: (_, _, _) => vacia(),
      ),
    ),
  );
}
