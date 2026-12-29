/// FactuPOS Apps de ANDROID (#3957, dueño 25-nov-2026): la gemela de la de Windows y la de Linux — mismo nombre, mismo
/// ícono. Lista las apps de FactuPOS para Android y permite instalar, actualizar, abrir y desinstalar cada una.
/// Android siempre pide confirmar cada instalación: la app baja el APK y abre el instalador del sistema.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'catalogo.dart';

const _canal = MethodChannel('factupos_apps/android');

class Marca {
  static const navy = Color(0xFF16305F);
  static const navyOscuro = Color(0xFF0F2447);
  static const celeste = Color(0xFF38BDF8);
  static const verde = Color(0xFF16A34A);
  static const fondo = Color(0xFFF3F5F9);
  static const tintaSuave = Color(0xFF64748B);
}

void main() => runApp(const AppFactuPOS());

class AppFactuPOS extends StatelessWidget {
  const AppFactuPOS({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FactuPOS Apps',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Marca.navy, primary: Marca.navy),
      scaffoldBackgroundColor: Marca.fondo,
      useMaterial3: true,
    ),
    home: const PantallaApps(),
  );
}

class PantallaApps extends StatefulWidget {
  const PantallaApps({super.key});
  @override
  State<PantallaApps> createState() => _EstadoApps();
}

class _EstadoApps extends State<PantallaApps> with WidgetsBindingObserver {
  List<AppCat>? _apps;
  Map<String, Instalada> _inst = {};
  String _error = '';
  bool _es32 = false;
  final Map<String, String> _avance = {}; // id → «Bajando 40 %» mientras baja
  final Set<String> _abiertas = {}; // #4201: apps con el detalle abierto (toque en la fila)
  String _codigo = ''; // #5046: «Código personal» guardado en este equipo
  DateTime _pedida = DateTime(2000); // cuándo se trajo la lista por última vez
  bool _faltaPermiso = false; // para actualizarse sola
  bool get _ocupado => _avance.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _leerCodigo().whenComplete(_cargar);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Al volver a la app se vuelve a pedir la lista: si quedó de fondo, mostraba la vieja y no salían las apps nuevas
  /// (#5050). Si se acaba de pedir (volvió del instalador), solo se mira qué quedó instalado.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    if (_apps == null) {
      if (_error.isNotEmpty) _cargar(); // la primera vez no había internet
      return;
    }
    if (DateTime.now().difference(_pedida) > const Duration(seconds: 30)) {
      _cargar(callado: true);
    } else {
      _leerInstaladas();
    }
  }

  /// [callado]: si no hay internet se deja la lista que estaba, sin poner el error encima.
  Future<void> _cargar({bool callado = false}) async {
    if (!callado) setState(() => _error = '');
    try {
      _es32 = await _canal.invokeMethod<bool>('es32') ?? false;
    } catch (_) {}
    try {
      final r = await http
          .get(Uri.parse(urlCatalogo), headers: cabeceras(_codigo))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw 'El servidor respondió ${r.statusCode}';
      final apps = leerCatalogo(r.body);
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _error = '';
      });
      _pedida = DateTime.now();
      await _leerInstaladas();
    } catch (e) {
      if (!mounted) return;
      if (callado) {
        await _leerInstaladas();
        return;
      }
      setState(
        () => _error = e is SocketException || e is TimeoutException
            ? 'Sin internet: no se pudo traer la lista de aplicaciones. Revise la conexión y vuelva a intentar.'
            : 'No se pudo traer la lista de aplicaciones ($e).',
      );
    }
  }

  Future<File> _archivoCodigo() async => File('${(await getApplicationSupportDirectory()).path}/codigo.txt');

  Future<void> _leerCodigo() async {
    try {
      final f = await _archivoCodigo();
      if (await f.exists()) _codigo = limpiarCodigo(await f.readAsString());
    } catch (_) {}
  }

  /// #5046: pide el código, lo guarda y vuelve a traer la lista. Vacío = quitarlo.
  Future<void> _pedirCodigo() async {
    final campo = TextEditingController(text: _codigo);
    final t = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Código personal'),
        content: TextField(
          controller: campo,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(helperText: 'Solo si se lo dieron. Déjelo vacío para quitarlo.'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, campo.text), child: const Text('Guardar')),
        ],
      ),
    );
    if (t == null || !mounted) return;
    final antes = _apps?.length ?? 0;
    _codigo = limpiarCodigo(t);
    try {
      await (await _archivoCodigo()).writeAsString(_codigo);
    } catch (_) {}
    await _cargar();
    if (mounted && _codigo.isNotEmpty && _error.isEmpty && (_apps?.length ?? 0) <= antes) {
      _aviso('Con ese código no aparece nada nuevo. Revíselo.');
    }
  }

  Future<void> _leerInstaladas() async {
    final apps = _apps ?? const [];
    try {
      final falta = await _canal.invokeMethod<bool>('faltaPermiso') ?? false;
      if (mounted && falta != _faltaPermiso) setState(() => _faltaPermiso = falta);
    } catch (_) {}
    try {
      final r = await _canal.invokeMapMethod<String, dynamic>('instalados', {
        'paquetes': [for (final a in apps) a.paquete],
      });
      if (!mounted) return;
      setState(
        () => _inst = {
          for (final e in (r ?? const {}).entries)
            if (e.value is Map)
              e.key: Instalada(
                ((e.value as Map)['versionCode'] as num?)?.toInt() ?? 0,
                '${(e.value as Map)['version'] ?? ''}',
              ),
        },
      );
      for (final a in apps) {
        if (a.id == 'apps') _canal.invokeMethod('nueva', a.versionCode).ignore(); // la baja y se instala al salir
      }
    } catch (_) {}
  }

  void _aviso(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 6)));

  /// Mientras baja una app, esta no se actualiza sola: Android la cerraría a media descarga.
  void _avisarOcupada() => _canal.invokeMethod('ocupada', _ocupado).ignore();

  Future<void> _instalar(AppCat a) async {
    setState(() => _avance[a.id] = 'Bajando…');
    _avisarOcupada();
    final cliente = http.Client();
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/descargas');
      if (await dir.exists()) await dir.delete(recursive: true); // lo bajado antes ya no sirve
      await dir.create(recursive: true);
      final archivo = File('${dir.path}/${a.id}-${a.versionCode}.apk');
      final req = http.Request('GET', Uri.parse(a.urlPara(es32: _es32)))..headers['User-Agent'] = agente;
      final r = await cliente.send(req).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw 'El servidor respondió ${r.statusCode}';
      final total = r.contentLength ?? a.tamano;
      var llevo = 0;
      final sal = archivo.openWrite();
      await for (final trozo in r.stream) {
        sal.add(trozo);
        llevo += trozo.length;
        if (mounted && total > 0) setState(() => _avance[a.id] = 'Bajando ${(llevo * 100 / total).floor()} %');
      }
      await sal.close();
      if (total > 0 && llevo < total) throw 'La descarga se cortó. Vuelva a intentar.';
      final res = await _canal.invokeMethod<String>('instalar', {'ruta': archivo.path, 'paquete': a.paquete});
      if (!mounted) return;
      switch (res) {
        case 'ok':
          _aviso('Confirme «Instalar» en la ventana de Android.');
        case 'permiso':
          _aviso(
            'Android pide permiso: active «Permitir de esta fuente» para FactuPOS Apps, vuelva y toque otra vez «${_inst.containsKey(a.paquete) ? 'Actualizar' : 'Instalar'}».',
          );
        case 'firma':
          await _firmaDistinta(a);
        default:
          _aviso('No se pudo abrir el instalador de Android.');
      }
    } catch (e) {
      if (mounted) {
        _aviso(e is SocketException || e is TimeoutException ? 'Sin internet: no se pudo bajar ${a.nombre}.' : '$e');
      }
    } finally {
      cliente.close();
      if (mounted) setState(() => _avance.remove(a.id));
      _avisarOcupada();
    }
  }

  /// La instalada salió con otra llave (versiones viejas de prueba): Android no deja instalar encima.
  Future<void> _firmaDistinta(AppCat a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Hay que desinstalar la versión vieja de ${a.nombre}'),
        content: const Text(
          'La que está en este teléfono se firmó con otra llave, y Android no deja instalar la nueva encima.\n\n'
          'Al desinstalarla se borra lo que esa app tenía guardado en este teléfono (configuración, y en FactuSuper las ventas que '
          'no se hayan enviado). Anote la configuración antes.\n\n'
          'Después de desinstalar, toque «Instalar».',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Desinstalar la vieja')),
        ],
      ),
    );
    if (ok == true) await _canal.invokeMethod('desinstalar', {'paquete': a.paquete});
  }

  Future<void> _desinstalar(AppCat a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('¿Desinstalar ${a.nombre}?'),
        content: const Text('Se borra también lo que esa app tenía guardado en este teléfono.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Desinstalar'),
          ),
        ],
      ),
    );
    if (ok == true) await _canal.invokeMethod('desinstalar', {'paquete': a.paquete});
  }

  Future<void> _abrir(AppCat a) async {
    final ok = await _canal.invokeMethod<bool>('abrir', {'paquete': a.paquete}) ?? false;
    if (!ok && mounted) _aviso('${a.nombre} no se puede abrir desde aquí.');
  }

  Future<void> _actualizarTodo() async {
    for (final a in [...?_apps]) {
      if (a.id != 'apps' && estadoDe(a, _inst[a.paquete]) == Estado.actualizar) {
        await _instalar(a);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    final pendientes = apps == null
        ? 0
        : apps.where((a) => a.id != 'apps' && estadoDe(a, _inst[a.paquete]) == Estado.actualizar).length;
    // #4201: el encabezado queda FIJO arriba; solo la lista se desliza por debajo.
    return Scaffold(
      body: Column(
        children: [
          _cabecera(pendientes),
          if (_faltaPermiso)
            Material(
              color: const Color(0xFFFACC15),
              child: InkWell(
                onTap: () => _canal.invokeMethod('pedirPermiso').ignore(),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: Text('Permitir que se actualice sola', textAlign: TextAlign.center, style: TextStyle(fontSize: 14)),
                  ),
                ),
              ),
            ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: RefreshIndicator(
                onRefresh: _cargar,
                child: CustomScrollView(
                  slivers: [
                    if (_error.isNotEmpty)
                      SliverToBoxAdapter(child: _cajaError())
                    else if (apps == null)
                      const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
                    else
                      SliverPadding(
                        padding: const EdgeInsets.only(top: 8),
                        sliver: SliverList.list(
                          children: [
                            for (final g in agrupar(apps))
                              for (final a in g.value) _tarjeta(a),
                          ],
                        ),
                      ),
                    if (apps != null)
                      SliverToBoxAdapter(
                        child: Center(
                          child: TextButton(
                            onPressed: _ocupado ? null : _pedirCodigo,
                            child: const Text('Código personal', style: TextStyle(fontSize: 12, color: Marca.tintaSuave)),
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// #4201 (dueño 6-dic-2026): franja DELGADA — solo logo, título y versión. «Actualizar todas» queda como un ícono
  /// chico con el número, a la derecha, y solo cuando hay algo que actualizar.
  Widget _cabecera(int pendientes) => Container(
    color: Marca.navy,
    padding: EdgeInsets.fromLTRB(14, MediaQuery.paddingOf(context).top + 6, 8, 6),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.asset('assets/icono.png', width: 26, height: 26),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'FactuPOS Apps',
            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ),
        if (pendientes > 0)
          IconButton(
            tooltip: pendientes == 1 ? 'Actualizar 1 aplicación' : 'Actualizar $pendientes aplicaciones',
            onPressed: _ocupado ? null : _actualizarTodo,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            padding: EdgeInsets.zero,
            icon: Badge(
              label: Text('$pendientes'),
              backgroundColor: Marca.verde,
              child: Icon(Icons.system_update_alt, color: _ocupado ? const Color(0xFF64748B) : Marca.celeste, size: 22),
            ),
          ),
        const SizedBox(width: 4),
        Text('v$versionApp', style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12)),
        const SizedBox(width: 6),
      ],
    ),
  );

  Widget _cajaError() => Padding(
    padding: const EdgeInsets.all(18),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            const Icon(Icons.cloud_off, size: 40, color: Marca.tintaSuave),
            const SizedBox(height: 10),
            Text(_error, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: _cargar, child: const Text('Volver a intentar')),
          ],
        ),
      ),
    ),
  );

  static IconData _icono(String id) => switch (id) {
    'apps' => Icons.apps,
    'factusuper' => Icons.shopping_cart_outlined,
    'factumovil' => Icons.phone_iphone,
    'factupos' => Icons.point_of_sale,
    'print' => Icons.print_outlined,
    'sms' => Icons.sms_outlined,
    'soporte' => Icons.support_agent,
    'brave' => Icons.public,
    'tvale' => Icons.tv,
    _ => Icons.android,
  };

  /// #4201 (dueño 6-dic-2026): la lista va COMPACTA — una fila baja por app (ícono, nombre y estado) con su botón
  /// a la DERECHA, solo ícono: bajar = Instalar, flecha verde = Actualizar, basurero = Eliminar (si está al día).
  /// Sin títulos de grupo: la lista va seguida, en el orden de los grupos.
  /// Al tocar la fila se abre el detalle (descripción, Abrir y, si hace falta, Eliminar).
  /// Botón de solo ícono, chico, para la derecha de la fila (#4201).
  static Widget _icono2(IconData ic, String ayuda, Color color, VoidCallback? accion) => IconButton(
    tooltip: ayuda,
    onPressed: accion,
    icon: Icon(ic, color: accion == null ? const Color(0xFFCBD5E1) : color, size: 24),
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 36, height: 36),
  );

  Widget _tarjeta(AppCat a) {
    final i = _inst[a.paquete];
    final est = estadoDe(a, i);
    final avance = _avance[a.id];
    final abierta = _abiertas.contains(a.id);
    final propia = a.id == 'apps';
    final linea =
        avance ??
        switch (est) {
          Estado.noInstalada => '${a.version}${a.tamano > 0 ? ' · ${megas(a.tamano)}' : ''}',
          Estado.alDia => '${i!.version} · al día',
          Estado.actualizar => '${i!.version} → ${a.version}',
        };
    final colorLinea = avance != null
        ? Marca.navy
        : est == Estado.actualizar
        ? Marca.verde
        : Marca.tintaSuave;
    final rojo = Colors.red.shade700;
    Widget? derecha;
    if (avance != null) {
      derecha = const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2));
    } else {
      derecha = switch (est) {
        Estado.noInstalada => _icono2(
          Icons.download_rounded,
          'Instalar',
          Marca.navy,
          _ocupado ? null : () => _instalar(a),
        ),
        Estado.actualizar => _icono2(
          Icons.system_update_alt,
          'Actualizar',
          Marca.verde,
          _ocupado ? null : () => _instalar(a),
        ),
        Estado.alDia =>
          propia ? null : _icono2(Icons.delete_outline, 'Eliminar', rojo, _ocupado ? null : () => _desinstalar(a)),
      };
    }
    final detalle = <Widget>[
      if (est != Estado.noInstalada && !propia && avance == null)
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => _abrir(a),
          child: const Text('Abrir'),
        ),
      if (est == Estado.actualizar && !propia && avance == null)
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: rojo,
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: _ocupado ? null : () => _desinstalar(a),
          child: const Text('Eliminar'),
        ),
    ];
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 2, 12, 2),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      color: Colors.white,
      child: InkWell(
        onTap: () => setState(() => abierta ? _abiertas.remove(a.id) : _abiertas.add(a.id)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: const Color(0xFFE8EEF8), borderRadius: BorderRadius.circular(8)),
                    child: Icon(_icono(a.id), color: Marca.navy, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.nombre,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.2),
                        ),
                        Text(
                          linea,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colorLinea, height: 1.2),
                        ),
                      ],
                    ),
                  ),
                  if (derecha != null) ...[const SizedBox(width: 8), derecha],
                ],
              ),
              if (abierta)
                Padding(
                  padding: const EdgeInsets.fromLTRB(40, 6, 0, 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (a.desc.isNotEmpty)
                        Text(a.desc, style: const TextStyle(fontSize: 12, color: Marca.tintaSuave)),
                      if (detalle.isNotEmpty) ...[const SizedBox(height: 6), Wrap(spacing: 6, children: detalle)],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
