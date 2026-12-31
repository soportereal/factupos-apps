"""#5019 — Print no se queda sin conectar al abrir. Corre en Linux y en Windows, sin pantalla ni servidor real.
Uso: python prueba_conexion.py [ruta a factupos_print_client.py]"""
import importlib.util, os, socket, sys, threading, time

ruta = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..', 'factupos_print_client.py'))
sys.path.insert(0, os.path.dirname(ruta))
spec = importlib.util.spec_from_file_location('fpc', ruta)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
m.hay_internet = lambda *a, **k: False
m.PrintQueueClient._periodic_update_check_loop = lambda self: None
m.PrintQueueClient._check_update_linux = lambda self: None
if hasattr(m, 'ESPERA_CONEXION'):
    m.websocket.setdefaulttimeout(3)        # en vez de los 20 s de verdad
fallas = []


def ok(nombre, bien, extra=''):
    print(('OK   ' if bien else 'MAL  ') + nombre, extra, flush=True)
    if not bien:
        fallas.append(nombre)


def mudo():
    """Acepta y no contesta nunca."""
    s = socket.socket()
    s.bind(('127.0.0.1', 0))
    s.listen(20)
    c = []

    def f():
        while True:
            c.append(s.accept()[0])
    threading.Thread(target=f, daemon=True).start()
    return s.getsockname()[1], c


def arrancar(port, **k):
    cl = m.PrintQueueClient({'servers': ['ws://127.0.0.1:%d' % port], 'reconnectInterval': 1, 'printers': []}, **k)
    t = threading.Thread(target=cl.connect, daemon=True)
    t.start()
    return cl, t


def esperar(cond, seg):
    fin = time.time() + seg
    while time.time() < fin and not cond():
        time.sleep(0.2)
    return cond()


port, c = mudo()
cl, t = arrancar(port)
ok('servidor que no contesta: vuelve a intentar', esperar(lambda: len(c) >= 2, 15), len(c))
cl.running = False


def ventana_sin_arrancar(*a):
    raise RuntimeError('main thread is not in main loop')


port, c = mudo()
cl, t = arrancar(port, on_log=ventana_sin_arrancar, on_status=ventana_sin_arrancar)
ok('la ventana todavía no arrancó: igual conecta', esperar(lambda: len(c) >= 1, 6), len(c))
ok('y el hilo sigue vivo', t.is_alive())
cl.running = False

s = socket.socket()
s.bind(('127.0.0.1', 0))
cerrado = s.getsockname()[1]
s.close()
cl, t = arrancar(cerrado, on_log=ventana_sin_arrancar, on_status=ventana_sin_arrancar)
time.sleep(5)
ok('sin red y sin ventana: el hilo sigue vivo', t.is_alive())
cl.running = False

print('FALLARON: ' + ', '.join(fallas) if fallas else 'TODO BIEN')
sys.stdout.flush()
os._exit(1 if fallas else 0)
