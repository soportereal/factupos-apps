"""#4771 — Prueba del .exe YA COMPILADO en un Windows de verdad (la corre GitHub Actions en print.yml).
Uso: python prueba_windows.py ruta\\FactuPOS_Print.exe      Necesita: websockets, pywin32
Usa un servidor de colas de mentira en esta misma máquina; print.yml bloquea los dominios reales en el archivo hosts."""
import asyncio, functools, http.server, json, os, shutil, subprocess, sys, threading, time
import websockets, win32com.client, win32gui
from win32com.shell import shell

D = r'C:\fp'
EXE = os.path.join(D, 'factupos-print.exe')
fallas = []
anunciar = {'version': None}


def ok(nombre, bien, extra=''):
    print(('OK   ' if bien else 'MAL  ') + nombre, extra, flush=True)
    if not bien:
        fallas.append(nombre)


def leer(n, defecto=None):
    try:
        with open(os.path.join(D, n), encoding='utf-8') as f:
            return [json.loads(x) for x in f] if n.endswith('jsonl') else json.load(f)
    except Exception:
        return defecto if defecto is not None else {}


def historia():
    return [(e['evento'], e['motivo']) for e in leer('bitacora.jsonl', [])]


def procesos():
    s = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq factupos-print.exe', '/FO', 'CSV', '/NH'], capture_output=True, text=True).stdout
    return s.count('factupos-print.exe')


def esperar(cond, seg=60):
    fin = time.time() + seg
    while time.time() < fin:
        if cond():
            return True
        time.sleep(0.5)
    return False


def pid_vivo():
    v = leer('vivo.json')
    return 0 if v.get('cerrado') else v.get('pid', 0)


def ventana_visible():
    vistas = []
    win32gui.EnumWindows(lambda h, _: vistas.append(h) if win32gui.IsWindowVisible(h)
                         and win32gui.GetWindowText(h).startswith('FactuPOS Print v') else None, None)
    return bool(vistas)


def abrir(*args):
    return subprocess.Popen([EXE, *args], cwd=D)


def matar_todo():
    for _ in range(3):
        subprocess.run(['taskkill', '/F', '/IM', 'factupos-print.exe'], capture_output=True)
        time.sleep(1)


def limpio():
    matar_todo()
    for n in ('vivo.json', 'bitacora.jsonl', 'bitacora_envio.json', 'reaperturas.json', 'fallo.txt', 'instalando.marca'):
        try:
            os.remove(os.path.join(D, n))
        except OSError:
            pass


remoto = {'ws': None, 'bucle': None, 'reg': {}, 'estado': None, 'resp': {}}


async def cola(ws, *_):
    async for m in ws:
        m = json.loads(m)
        if m.get('action') == 'equipo_estado':
            remoto['estado'] = m['impresoras']
        elif m.get('action') == 'cola_ocupada':
            await ws.send(json.dumps({'ok': True, 'action': 'cola_ocupada', 'en_uso': 'OTRA-PC' if m['cola'] == '399' else '', 'apagado': ''}))
        elif m.get('action') == 'equipo_respuesta':
            remoto['resp'][m['id']] = m
        elif m.get('action') in ('register', 'subscribe'):
            remoto.update(ws=ws, bucle=asyncio.get_running_loop(), reg=m)
            r = {'ok': True, 'action': 'registered', 'queues': ['301']}
            if anunciar['version']:
                r.update(latestVersion=anunciar['version'], downloadUrl='http://127.0.0.1:8099/nuevo.exe')
                anunciar['version'] = None
            await ws.send(json.dumps(r))


def pedir(que, datos=None, n=[0]):
    """#5045: lo mismo que manda el servidor de colas cuando soporte configura desde el panel."""
    n[0] += 1
    i = 'pedido-%d' % n[0]
    asyncio.run_coroutine_threadsafe(remoto['ws'].send(json.dumps({'action': 'equipo_pedido', 'id': i, 'que': que, 'datos': datos or {}})), remoto['bucle'])
    esperar(lambda: i in remoto['resp'], 16)
    return remoto['resp'].get(i, {'ok': False, 'error': 'sin respuesta'})


def servir_cola():
    async def main():
        async with websockets.serve(cola, '127.0.0.1', 9399):
            await asyncio.Future()
    asyncio.run(main())


os.makedirs(D, exist_ok=True)
matar_todo()
shutil.copy(sys.argv[1], EXE)
os.makedirs(r'C:\fpweb', exist_ok=True)
for n in ('nuevo.exe', 'FactuPOS-Print-Windows.exe', 'FactuPOS-Print-Windows-x86.exe'):
    shutil.copy(sys.argv[1], os.path.join(r'C:\fpweb', n))
json.dump({'servers': ['ws://127.0.0.1:9399'], 'clientId': 'PRUEBA-CI', 'token': '', 'reconnectInterval': 2, 'autoHide': False,
           'printers': [{'queueCode': '301', 'empresa': 'prueba', 'windowsPrinter': 'Microsoft Print to PDF', 'printMode': 'raw',
                         'transport': 'cups', 'address': 'Microsoft Print to PDF', 'printerCode': '301'}]},
          open(os.path.join(D, 'config.json'), 'w'))
threading.Thread(target=servir_cola, daemon=True).start()
web = http.server.ThreadingHTTPServer(('127.0.0.1', 8099), functools.partial(http.server.SimpleHTTPRequestHandler, directory=r'C:\fpweb'))
threading.Thread(target=web.serve_forever, daemon=True).start()

# 1. abre, con vigilante (cada uno son 2 procesos: el arrancador de PyInstaller y el programa)
limpio()
abrir('--hidden')
ok('abre y lo anota', esperar(lambda: historia() == [('abrio', 'windows')]), historia())
ok('programa + vigilante', esperar(lambda: procesos() == 4, 30), procesos())
time.sleep(5)

# 1b. acceso directo: lo crea si falta, y si alguien lo renombró no pone otro
esc = [shell.SHGetFolderPath(0, c, None, 0) for c in (0x10, 0x19)]
accesos = lambda: [os.path.join(c, n) for c in esc for n in os.listdir(c) if 'FactuPOS' in n and n.endswith('.lnk')]
ok('crea el acceso directo', esperar(lambda: len(accesos()) == 1, 20), accesos())
if accesos():
    destino = win32com.client.Dispatch('WScript.Shell').CreateShortcut(accesos()[0]).TargetPath
    ok('y apunta al programa', destino.lower() == EXE.lower(), destino)
    # #4830: con el programa abierto, si lo borran vuelve solo; si lo renombran, no pone otro
    p0 = pid_vivo()
    os.remove(accesos()[0])
    ok('borrado: vuelve solo', esperar(lambda: len(accesos()) == 1, 45), accesos())
    ok('sin reiniciar el programa', p0 and pid_vivo() == p0, (p0, pid_vivo()))
    os.rename(accesos()[0], os.path.join(esc[0], 'Impresora FactuPOS.lnk'))
    time.sleep(40)
    ok('renombrado con el programa abierto: no pone otro', len(accesos()) == 1, accesos())

# 1c. configurar desde el panel (#5045), con una impresora de verdad que escribe en un archivo
SAL = os.path.join(D, 'sal.bin')
x = subprocess.run(['powershell', '-NoProfile', '-Command', f"Add-PrinterPort -Name '{SAL}'; Add-PrinterDriver -Name 'Generic / Text Only'; Add-Printer -Name 'Caja ñ' -DriverName 'Generic / Text Only' -PortName '{SAL}'"],
                   capture_output=True, text=True)
imp = lambda: leer('config.json').get('printers', [])
ok('manda su identificador', len(remoto['reg'].get('equipoId', '')) > 8 and remoto['reg'].get('remoto') == 1, remoto['reg'])
ok('informa qué impresora tiene', bool(remoto['estado']) and remoto['estado'][0]['impresora'] == 'Microsoft Print to PDF', remoto['estado'])
l = pedir('listar')
ok('lista las instaladas', any(i['nombre'] == 'Caja ñ' and i['estado'] == 'lista' for i in l.get('instaladas', [])), (l, x.stderr))
b = {'huella': l.get('huella'), 'indice': 0, 'cola': '305', 'empresa': 'prueba', 'impresora': 'Caja ñ', 'modo': 'raw', 'corte': True}
ok('una que no está instalada no', 'no está instalada' in pedir('poner', dict(b, impresora=r'C:\Windows\notepad.exe')).get('error', ''))
ok('una cola que otro equipo atiende no', 'ya existe en otro equipo: OTRA-PC' in pedir('poner', dict(b, cola='399')).get('error', ''))
y = pedir('poner', b)
ok('la cambia', y.get('ok') and imp()[0]['windowsPrinter'] == 'Caja ñ' and imp()[0]['queueCode'] == '305', y)
ok('y se reconecta con la cola nueva', esperar(lambda: remoto['reg'].get('queues') == [{'code': '305', 'empresa': 'prueba'}], 20), remoto['reg'])
l = pedir('listar')
y = pedir('probar', {'huella': l.get('huella'), 'indice': 0})
ok('la prueba sale en la impresora', y.get('ok') and esperar(lambda: os.path.exists(SAL) and b'Prueba de Soporte' in open(SAL, 'rb').read(), 20), (y, x.stderr, os.path.exists(SAL) and open(SAL, 'rb').read()[:200]))
y = pedir('volver', {'huella': l.get('huella')})
ok('vuelve a la anterior', y.get('ok') and imp()[0]['windowsPrinter'] == 'Microsoft Print to PDF' and imp()[0]['queueCode'] == '301', y)
esperar(lambda: remoto['reg'].get('queues') == [{'code': '301', 'empresa': 'prueba'}], 20)

# 2. una sola copia
p1 = pid_vivo()
s = abrir()
try:
    s.wait(40)
except subprocess.TimeoutExpired:
    pass
ok('segunda copia se va', s.poll() is not None and pid_vivo() == p1 and procesos() == 4, procesos())
ok('y muestra la ventana de la primera', esperar(ventana_visible, 10))

# 3. matarlo: se reabre solo y lo anota
subprocess.run(['taskkill', '/F', '/PID', str(p1)], capture_output=True)
ok('matado: se reabre solo', esperar(lambda: pid_vivo() not in (0, p1)), historia())
ok('y queda anotado', historia()[-2:] == [('cerro', 'inesperado'), ('abrio', 'reabierto')], historia())
for _ in range(2):
    time.sleep(6)
    p = pid_vivo()
    subprocess.run(['taskkill', '/F', '/PID', str(p)], capture_output=True)
    esperar(lambda: pid_vivo() not in (0, p))
time.sleep(6)
p = pid_vivo()
subprocess.run(['taskkill', '/F', '/PID', str(p)], capture_output=True)
time.sleep(25)
ok('tope de 3 reaperturas', procesos() == 0 and historia().count(('abrio', 'reabierto')) == 3, historia())

# 4. apagado de Windows: motivo correcto y NO se reabre
limpio()
abrir('--hidden')
esperar(pid_vivo)
time.sleep(8)
h = win32gui.FindWindow('FactuPOSPrintApagado', None)
ok('hay quien escuche el apagado', bool(h))
if h:
    win32gui.SendMessage(h, 0x0016, 1, 0)
ok('apagado anotado', esperar(lambda: ('cerro', 'windows') in historia(), 10), historia())
subprocess.run(['taskkill', '/F', '/PID', str(leer('vivo.json').get('pid', 0))], capture_output=True)
time.sleep(15)
ok('cerrado bien: no se reabre y el vigilante se va', procesos() == 0, procesos())

# 5. actualización con el vigilante corriendo: el .exe se tiene que poder reemplazar
limpio()
antes = os.stat(EXE).st_mtime
anunciar['version'] = '99.0'
abrir('--hidden')
ok('actualización: vuelve a abrir', esperar(lambda: historia()[-2:] == [('cerro', 'actualizacion'), ('abrio', 'actualizacion')], 120), historia())
time.sleep(5)
ok('el .exe es el nuevo y no quedó _new', os.stat(EXE).st_mtime != antes and not os.path.exists(os.path.join(D, 'factupos-print_new.exe')),
   os.listdir(D))
ok('sigue con vigilante', esperar(lambda: procesos() == 4, 30), procesos())
ok('sin internet: todo quedó pendiente de mandar', len(leer('bitacora_envio.json', [])) == len(historia()))
ok('renombrado: no puso otro', len(accesos()) == 1, accesos())
limpio()

if fallas:
    print('\n--- log ---')
    print(open(os.path.join(D, 'print_client.log'), encoding='utf-8', errors='replace').read()[-6000:])
    sys.exit('FALLARON: ' + ', '.join(fallas))
print('TODO BIEN')
