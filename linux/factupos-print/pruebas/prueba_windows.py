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
registros = []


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


async def cola(ws, *_):
    async for m in ws:
        if json.loads(m).get('action') in ('register', 'subscribe'):
            registros.append(time.time())
            r = {'ok': True, 'action': 'registered', 'queues': ['301']}
            if anunciar['version']:
                r.update(latestVersion=anunciar['version'], downloadUrl='http://127.0.0.1:8099/nuevo.exe')
                anunciar['version'] = None
            await ws.send(json.dumps(r))


def servir_cola():
    async def main():
        async with websockets.serve(cola, '127.0.0.1', 9399):
            await asyncio.Future()
    asyncio.run(main())


async def puente(lee, escribe):
    """La primera conexión se acepta y no se contesta (#5019); las otras pasan a la cola."""
    mudas.append(1)
    if len(mudas) == 1:
        await asyncio.sleep(600)
    l2, e2 = await asyncio.open_connection('127.0.0.1', 9399)

    async def pasar(a, b):
        while True:
            d = await a.read(65536)
            if not d:
                b.close()
                return
            b.write(d)
            await b.drain()
    await asyncio.gather(pasar(lee, e2), pasar(l2, escribe), return_exceptions=True)


mudas = []


def servir_puente():
    async def main():
        async with await asyncio.start_server(puente, '127.0.0.1', 9398):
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
threading.Thread(target=servir_puente, daemon=True).start()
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

# 6. #5019: el servidor acepta y no contesta la primera vez: Print se cansa de esperar y se registra en el otro intento
conf = leer('config.json')
conf['servers'] = ['ws://127.0.0.1:9398']
json.dump(conf, open(os.path.join(D, 'config.json'), 'w'))
registros.clear()
abrir('--hidden')
ok('sin respuesta al abrir: espera', esperar(lambda: len(mudas) == 1, 30) and not registros, (len(mudas), len(registros)))
ok('y vuelve a intentar solo', esperar(lambda: len(registros) == 1, 45), (len(mudas), len(registros)))
limpio()

if fallas:
    print('\n--- log ---')
    print(open(os.path.join(D, 'print_client.log'), encoding='utf-8', errors='replace').read()[-6000:])
    sys.exit('FALLARON: ' + ', '.join(fallas))
print('TODO BIEN')
