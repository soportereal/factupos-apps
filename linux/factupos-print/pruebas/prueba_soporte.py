"""#5019 — la corre prueba_soporte.ps1 en GitHub (print.yml)."""
import functools, glob, hashlib, http.server, json, logging, os, shutil, subprocess, sys, threading, time
import tkinter as tk
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
import print_soporte as ps

W = os.environ['SUMA']; WEB = os.path.join(W, 'web'); D = os.path.join(W, 'datos'); os.makedirs(D, exist_ok=True)
EXE = os.path.join(r'C:\Program Files', ps.APP, ps.APP + '.exe')
fallas, notas, detalles, avisos, cuenta = [], [], [], [], [0]


def ok(n, bien, extra=''):
    print(('OK   ' if bien else 'MAL  ') + n, '' if bien else (extra, detalles), flush=True)
    if not bien:
        fallas.append(n)


http.server.SimpleHTTPRequestHandler.log_message = lambda *a: None
s = http.server.ThreadingHTTPServer(('127.0.0.1', 8098), functools.partial(http.server.SimpleHTTPRequestHandler, directory=WEB))
threading.Thread(target=s.serve_forever, daemon=True).start()
ps.MANIFIESTO, ps.INSTALADOR = 'http://127.0.0.1:8098/m.json', 'http://127.0.0.1:8098/i.msi'
ps.QUIETO = 2
root = tk.Tk(); root.withdraw()
ocupado = [False]
app = ps.Soporte(root, D, lambda: 'equipo-1', lambda: ocupado[0], lambda: cuenta[0], lambda m, d: (notas.append(m), detalles.append(d)), logging.getLogger(), lambda: avisos.append(1))


def poner(msi='bueno', version='1.5.3', huella=None, **p):
    shutil.copy(os.path.join(W, msi + '.msi'), os.path.join(WEB, 'i.msi'))
    h = hashlib.sha256(open(os.path.join(WEB, 'i.msi'), 'rb').read()).hexdigest()
    json.dump({'activo': False, 'version': version, 'sha256': huella or h, 'print': dict({'activo': True, 'porcentaje': 100}, **p)}, open(os.path.join(WEB, 'm.json'), 'w'))


def vuelta(contesta=None, olvida=True, mientras=None):
    """Una revisión, con la ventana de verdad. contesta: 'si' | 'no' | 'x' → (resultado, ¿salió la ventanita?, lo anotado)"""
    if olvida and os.path.exists(app.archivo):
        os.remove(app.archivo)
    notas.clear(); detalles.clear(); r = []; vista = [False]; textos = []
    ventana = [None]
    original = ps.Ventanita
    class V(original):
        def __init__(self, *a):
            super().__init__(*a); ventana[0] = self
    ps.Ventanita = V
    def hilo():
        try:
            r.append(app.revisar())
        except Exception as e:
            r.append('error: %r' % e)
    threading.Thread(target=hilo, daemon=True).start()
    fin = time.time() + 400

    def tic():
        """Cada 50 ms dentro de mainloop(), como en el programa de verdad."""
        v = ventana[0]
        if v and v.w and not vista[0] and hasattr(v, 'b_si'):
            vista[0] = True; textos.append(v.texto.cget('text'))
            for t in ('<Return>', '<space>'):
                v.w.event_generate(t)
            root.after(300, lambda: (ok('Enter y espacio no contestan', not v.listo.is_set()), 
                                     {'si': v.b_si.invoke, 'no': v.b_no.invoke, 'x': lambda: v._contestar(False)}[contesta]()))
        if mientras:
            mientras()
        if r or time.time() > fin:
            root.after(300, root.quit)
        else:
            root.after(50, tic)
    root.after(50, tic); root.mainloop()
    v = ventana[0]
    if v and v.w:
        textos.append(v.texto.cget('text')); v._cerrar()
    ps.Ventanita = original
    return (r or ['no terminó'])[0], textos, list(notas)


def ident():
    return subprocess.run([EXE, '--get-id'], stdout=subprocess.PIPE).stdout.decode().strip()


sys.stdout.reconfigure(encoding='utf-8')
def como_vieja():
    """El publicado ya trae el actualizador: sin él queda como las versiones de antes."""
    subprocess.run(['schtasks', '/End', '/TN', 'FactuPOS Actualizacion'], capture_output=True); subprocess.run(['schtasks', '/Delete', '/F', '/TN', 'FactuPOS Actualizacion'], capture_output=True)
    subprocess.run(['taskkill', '/F', '/IM', 'FactuPOS-Actualizacion.exe'], capture_output=True); time.sleep(1); shutil.rmtree(r'C:\Program Files\FactuPOS Actualizacion', ignore_errors=True)


print('== No está instalado')
ok('lo ve', ps.situacion() == 'no', ps.situacion()); ok('este Windows sirve', ps.sirve_este_windows())
# Uno viejo, esté donde esté: 32 bits, otra carpeta, otro nombre, solo el servicio
import winreg
U = r'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
def finge(nombre, carpeta):
    os.makedirs(carpeta); shutil.copy(r'C:\Windows\System32\whoami.exe', os.path.join(carpeta, nombre + '.exe'))
def entrada(vista, nombre, donde, icono=''):
    with winreg.CreateKeyEx(winreg.HKEY_LOCAL_MACHINE, U + '\\' + nombre, 0, winreg.KEY_WRITE | vista) as k:
        winreg.SetValueEx(k, 'DisplayName', 0, winreg.REG_SZ, nombre); winreg.SetValueEx(k, 'InstallLocation', 0, winreg.REG_SZ, donde); winreg.SetValueEx(k, 'DisplayIcon', 0, winreg.REG_SZ, icono)
def saca(vista, nombre):
    winreg.DeleteKeyEx(winreg.HKEY_LOCAL_MACHINE, U + '\\' + nombre, vista, 0)
X86 = r'C:\Program Files (x86)'
c = os.path.join(X86, ps.APP); finge(ps.APP, c); ok('ve uno de 32 bits', ps.situacion() == 'viejo', ps.instalados()); shutil.rmtree(c)
for vista, bits in ((winreg.KEY_WOW64_32KEY, 32), (winreg.KEY_WOW64_64KEY, 64)):
    c = r'C:\Otra carpeta\uno'; finge('Soporte Remoto SRL', c); entrada(vista, 'Soporte Remoto SRL', c)
    ok('ve uno en otra carpeta y con otro nombre, registro de %d' % bits, ps.situacion() == 'viejo' and len(ps.instalados()) == 1, ps.instalados())
    entrada(vista, 'Soporte Remoto SRL', '', '"%s\\Soporte Remoto SRL.exe",0' % c); ok('    y por su ícono', ps.situacion() == 'viejo', ps.instalados())
    saca(vista, 'Soporte Remoto SRL'); ok('    sin registro no lo inventa', ps.situacion() == 'no', ps.instalados()); shutil.rmtree(r'C:\Otra carpeta')
c = r'C:\Otra carpeta\dos'; finge('Soporte Remoto SRL', c); subprocess.run(['sc', 'create', 'Soporte Remoto SRL', 'binPath=', '"%s\\Soporte Remoto SRL.exe" --service' % c], stdout=subprocess.DEVNULL)
ok('ve uno por su servicio', ps.situacion() == 'viejo', ps.instalados()); subprocess.run(['sc', 'delete', 'Soporte Remoto SRL'], stdout=subprocess.DEVNULL); shutil.rmtree(r'C:\Otra carpeta')
c = os.path.join(X86, 'RustDesk'); finge('RustDesk', c); ok('un RustDesk ajeno no es nuestro', ps.situacion() == 'otro', ps.instalados())
poner(); r = vuelta(); ok('    no pregunta ni instala, y lo anota', r == ('otro', [], ['otro_programa']), r); r = vuelta(olvida=False); ok('    una sola vez', r == ('otro', [], []), r)
t = os.path.join(os.environ['APPDATA'], 'RustDesk', 'config'); os.makedirs(t, exist_ok=True); open(os.path.join(t, 'RustDesk2.toml'), 'w').write("[options]\ncustom-rendezvous-server = 'remote.factupos.com'\n")
ok('el que apunta a nuestro servidor sí', ps.situacion() == 'viejo', ps.instalados()); shutil.rmtree(c); shutil.rmtree(os.path.dirname(t))
ok('no quedó nada de la prueba', ps.situacion() == 'no', ps.instalados())
poner(activo=False); r = vuelta(); ok('interruptor apagado: nada', r == ('no le toca', [], []), r)
poner(porcentaje=0); r = vuelta(); ok('no elegido: nada', r == ('no le toca', [], []), r)
json.dump({'activo': True, 'version': '1.5.3', 'sha256': 'x'}, open(os.path.join(WEB, 'm.json'), 'w')); r = vuelta(); ok('sin la parte de Print: nada', r[0] == 'no le toca', r)
open(os.path.join(WEB, 'm.json'), 'w').write('<html>'); r = vuelta(); ok('manifiesto ilegible: nada', r[0].startswith('error') and not r[1] and not r[2], r)
os.remove(os.path.join(WEB, 'm.json')); r = vuelta(); ok('sin internet: nada', r[0].startswith('error') and not r[1], r)
poner(porcentaje=0, equipos=[hashlib.sha256(b'print:equipo-1').hexdigest()])
ocupado[0] = True; r = vuelta(); ok('imprimiendo: espera', r == ('ocupado', [], []) and not os.path.exists(app.archivo), r); ocupado[0] = False
def imprime(): cuenta[0] += 1
r = vuelta(mientras=imprime); ok('acaba de imprimir: espera', r[0] == 'ocupado', r)
r = vuelta('no'); ok('elegido: pregunta con el texto pedido', r[1][:1] == ['¿Desea instalar FactuPOS Remoto para recibir soporte?'], r)
ok('dice que no: no instala y queda anotado', r[0] == 'rechazo' and r[2] == ['rechazo'] and ps.situacion() == 'no', r)
r = vuelta(olvida=False); ok('no vuelve a preguntar', r == ('esperando', [], []), r)
ok('por 30 días', 29.9 < (json.load(open(app.archivo))['hasta'] - time.time()) / 86400 < 30.1)
r = vuelta('x'); ok('cerrarla es que no', r[0] == 'rechazo', r)
for nombre, k, porque in (('huella distinta', dict(huella='0' * 64), 'la huella no coincide'), ('firmado por otro', dict(msi='ajeno'), '(Otra Empresa)'), ('alterado', dict(msi='alterado'), 'firma HashMismatch')):
    poner(**k); r = vuelta('si')
    ok(nombre + ': no instala y lo dice', r[0] == 'no_se_instalo' and r[2] == ['acepto', 'no_se_instalo'] and 'sigue funcionando' in r[1][-1] and ps.situacion() == 'no', r)
    ok('    y por ese motivo', porque in detalles[-1])
poner(); os.remove(os.path.join(WEB, 'i.msi')); r = vuelta('si'); ok('no se puede descargar: lo dice', r[0] == 'no_se_instalo' and ps.situacion() == 'no', r)
real = subprocess.run
class C: returncode = 1602
ps.subprocess.run = lambda a, **k: C if 'msiexec' in a[0] else real(a, **k)
poner(); r = vuelta('si'); ok('no dan el permiso de Windows', r[0] == 'sin_permiso' and r[2] == ['acepto', 'sin_permiso'], r)
ps.subprocess.run = real
# mientras instala nadie puede cambiar el archivo
cambio = []
def meter():
    for f in glob.glob(os.path.join(os.environ['TEMP'], 'fp-soporte-*', '*.msi')):
        if os.path.getsize(f) == os.path.getsize(os.path.join(W, 'bueno.msi')) and subprocess.run('tasklist | findstr /i msiexec', shell=True, stdout=subprocess.DEVNULL).returncode == 0:
            try:
                open(f, 'r+b').close(); cambio.append('se pudo')
            except OSError:
                cambio.append('trabado')
r = vuelta('si', mientras=meter)
ok('acepta: se instala el firmado de verdad', r[0] == 'instalado' and r[2] == ['acepto', 'instalado'] and ps.situacion() in ('viejo', 'nuevo'), r)
ok('y avisa que quedó', 'quedó instalado' in r[1][-1] and avisos == [1], r); como_vieja()
ok('mientras instala el archivo está trabado', bool(cambio) and set(cambio) == {'trabado'}, set(cambio))
ico = [f for c in (r'C:\Users\Public\Desktop', os.path.join(os.environ['USERPROFILE'], 'Desktop')) for f in os.listdir(c) if 'soporte' in f.lower()]
ok('deja el ícono en el escritorio', bool(ico), ico); print('    ícono:', ico)
ok('no deja archivos sueltos', not glob.glob(os.path.join(os.environ['TEMP'], 'fp-soporte-*')))
if fallas:
    sys.exit('FALLARON: ' + ', '.join(fallas))
# El ID lo lee la misma función del programa, recién instalado y en un hilo (así corre después de instalar): no puede quedarse pegada
import ast
f = [n for n in ast.parse(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'factupos_print_client.py'), encoding='utf-8').read()).body if isinstance(n, ast.FunctionDef) and n.name == 'id_de_soporte']
ns = {'os': os, 'IS_LINUX': False, 'soporte': ps}; exec(compile(ast.Module(f, []), 'print', 'exec'), ns)
for espera in (0, 60):
    time.sleep(espera); leido = []; t0 = time.time()
    h = threading.Thread(target=lambda: leido.append(ns['id_de_soporte']()), daemon=True); h.start(); h.join(60)
    print('    %d s después de instalar: %s en %.1f s' % (espera, 'PEGADA' if not leido else '%d cifras' % len(leido[0]), time.time() - t0), flush=True)
ok('Print lee el ID después de instalar', bool(leido) and 6 <= len(leido[0]) <= 12, leido)
time.sleep(12); uno = ident(); ok('contesta su ID', 6 <= len(uno) <= 12, len(uno))
r = vuelta(olvida=False); ok('la misma versión no se repite', r == ('hecha', [], []), r)

print('== Ya está, es vieja')
p = os.path.join(W, 'c'); os.makedirs(p, exist_ok=True); shutil.copy(r'C:\Windows\System32\cmd.exe', os.path.join(p, ps.APP + '.exe'))
x = subprocess.Popen('"%s" /k rem --cm' % os.path.join(p, ps.APP + '.exe'), stdin=subprocess.PIPE, stdout=subprocess.DEVNULL); time.sleep(2)
r = vuelta(); ok('con una sesión de soporte abierta: espera', r[0] == 'ocupado', r); x.kill(); time.sleep(1)
r = vuelta(); ok('la actualiza sin ventanita', r[0] == 'actualizado' and r[1] == [] and r[2] == ['actualizado'], r)
time.sleep(12); ok('conserva el ID', ident() == uno)
# El instalador de hoy todavía no quita el viejo: Print lo tiene que decir
ps.COMPROBAR = 3; c = os.path.join(X86, 'Soporte Remoto SRL'); finge('Soporte Remoto SRL', c)
como_vieja(); r = vuelta(); ok('si quedan dos, lo anota', r[0] == 'actualizado' and 'quedaron_dos' in r[2] and 'cambio_id' not in r[2], r); shutil.rmtree(c)
como_vieja(); json.dump({'antes': '111222333'}, open(app.archivo, 'w')); r = vuelta(olvida=False); ok('si cambió el ID, lo anota aunque se haya cerrado a mitad', 'cambio_id' in r[2], r)
print('== Ya está la nueva')
act = r'C:\Program Files\FactuPOS Actualizacion\FactuPOS-Actualizacion.exe'
if not os.path.exists(act):     # el instalador publicado desde el 29-dic-2026 ya lo trae
    os.makedirs(os.path.dirname(act), exist_ok=True); open(act, 'w').close()
r = vuelta(); ok('no hace nada', r == ('nuevo', [], []), r)
print('TODO BIEN' if not fallas else 'FALLARON: ' + ', '.join(fallas)); sys.exit(bool(fallas))
