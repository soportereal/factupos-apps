"""#5019 — El .bat con que Print se actualiza, corriendo en un Windows de verdad con un programita de mentira.
Se corre el guion de la 4.70 (para ver la falla) y el nuevo, los dos con los mismos problemas."""
import ast, concurrent.futures, glob, os, shutil, subprocess, sys, time
import win32file

AQUI = os.path.dirname(os.path.abspath(__file__))
fuente = open(os.path.join(AQUI, '..', 'factupos_print_client.py'), encoding='utf-8').read()
ns = {}
for n in ast.parse(fuente).body:
    if isinstance(n, ast.FunctionDef) and n.name == '_guion_actualizar':
        exec(compile(ast.Module([n], []), 'cliente', 'exec'), ns)
nuevo_guion = ns['_guion_actualizar']


def guion_470(exe, nuevo):
    return f'''@echo off
timeout /t 3 /nobreak >nul
set n=0
:borrar
del "{exe}" 2>nul
if not exist "{exe}" goto listo
set /a n+=1
if %n% lss 15 (ping -n 2 127.0.0.1 >nul & goto borrar)
:listo
if not exist "{exe}" ren "{nuevo}" "{exe}"
start "" "{exe}"
del "%~f0"
'''


CSC = r'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
T = os.path.join(os.environ['RUNNER_TEMP'], 'act')
shutil.rmtree(T, ignore_errors=True); os.makedirs(T)
for v in ('vieja', 'nueva'):
    open(os.path.join(T, v + '.cs'), 'w').write('class P{static void Main(){var d=System.AppDomain.CurrentDomain.BaseDirectory;'
        'System.IO.File.AppendAllText(d+"abrio.txt","%s ");System.Threading.Thread.Sleep(300000);}}' % v)
    subprocess.run([CSC, '/nologo', '/target:winexe', '/out:' + os.path.join(T, v + '.exe'), os.path.join(T, v + '.cs')], check=True)


def tomar(f):
    """Como un antivirus: lo tiene abierto y no deja ni borrarlo ni cambiarle el nombre."""
    return win32file.CreateFile(f, win32file.GENERIC_READ, win32file.FILE_SHARE_READ, None, win32file.OPEN_EXISTING, 0, None)


def caso(cual, guion, problema):
    n = 'p%s%s' % (cual, problema)               # cada caso con su nombre: corren todos a la vez
    d = os.path.join(T, n); os.makedirs(d)
    exe, nuevo = n + '.exe', n + '_new.exe'
    shutil.copy(os.path.join(T, 'vieja.exe'), os.path.join(d, exe)); shutil.copy(os.path.join(T, 'nueva.exe'), os.path.join(d, nuevo))
    colgada = None
    if problema == 'colgada':
        colgada = subprocess.Popen([os.path.join(d, exe)], cwd=d); time.sleep(3); os.remove(os.path.join(d, 'abrio.txt'))
    h = {'nuevo_tomado': nuevo, 'viejo_tomado': exe}.get(problema)
    h = tomar(os.path.join(d, h)) if h else None
    bat = os.path.join(d, 'updater.bat'); open(bat, 'w', encoding='ascii').write(guion(exe, nuevo))
    if cual == '470':
        subprocess.Popen(['cmd.exe', '/c', bat], cwd=d, creationflags=0x00000008, close_fds=True)
    else:                                        # igual que la app
        subprocess.Popen(['cmd.exe', '/c', bat], cwd=d, creationflags=0x08000000, close_fds=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if h:
        time.sleep(30); h.Close()
    fin = time.time() + 100; abrio = ''
    while time.time() < fin:
        time.sleep(2)
        try: abrio = open(os.path.join(d, 'abrio.txt')).read().strip()
        except OSError: pass
        if not os.path.exists(bat) and (abrio or time.time() > fin - 60): break
    r = dict(abrio=abrio or 'NADA', programa=os.path.exists(os.path.join(d, exe)), sobra=[os.path.basename(x) for x in glob.glob(d + '/*') if not x.endswith((exe, 'abrio.txt'))])
    subprocess.run(['taskkill', '/F', '/IM', exe], capture_output=True)
    return cual, problema, r


sys.stdout.reconfigure(encoding='utf-8')
mal = 0
with concurrent.futures.ThreadPoolExecutor(8) as e:
    for f in [e.submit(caso, c, g, p) for p in ('nada', 'nuevo_tomado', 'viejo_tomado', 'colgada') for c, g in (('470', guion_470), ('471', nuevo_guion))]:
        c, p, r = f.result()
        bien = r['abrio'] == 'nueva' and r['programa'] and not r['sobra']
        print(('OK   ' if bien else 'MAL  ' if c == '471' else 'ASÍ FALLA LA 4.70: ') + c, p, r, flush=True)
        mal += c == '471' and not bien
print('TODO BIEN' if not mal else 'FALLARON %d' % mal); sys.exit(bool(mal))
