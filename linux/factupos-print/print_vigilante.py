#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
print_vigilante.py — #4771: bitácora de aperturas y cierres, vigilante y copia única de FactuPOS Print.
SOLO WINDOWS (factupos_print_client.py lo importa dentro de `if IS_WINDOWS`): el auto-update de Linux reemplaza
únicamente el .py principal, así que allá este archivo puede no existir. PyInstaller lo mete solo en el .exe.

Archivos, en la carpeta de datos de la app:
  vivo.json            la corrida actual: última hora viva (cada 60 s) y, al cerrar, por qué
  bitacora.jsonl       historia local (últimos RENGLONES_MAX)
  bitacora_envio.json  lo que falta mandar a soportereal.com
  fallo.txt            rastro de una caída del intérprete (faulthandler)
  reaperturas.json     cuándo reabrió el vigilante, para no quedar en bucle
"""
import faulthandler
import getpass
import json
import os
import subprocess
import sys
import threading
import time
import traceback
import urllib.error
import urllib.request
import uuid
from datetime import datetime

URL_BITACORA = 'https://soportereal.com/api/apps/bitacora.php'
LATIDO = 60                 # cada cuánto se anota «sigo vivo»
ENVIO_CADA = 180
RENGLONES_MAX = 2000
ENVIO_MAX = 500             # pendientes sin internet; más viejos se quedan solo en la máquina
DETALLE_MAX = 4000
REAPERTURAS_MAX = 3
REAPERTURAS_SEG = 600
REVISAR_ACCESO = 30         # cada cuánto se mira que siga el acceso directo del escritorio
ESPERA_REABRIR = 3          # deja que el instalador mate a los dos antes de reabrir

MUTEX_SESION = 'Local\\FactuPOSPrint_Sesion'
MUTEX_EQUIPO = 'Global\\FactuPOSPrint_Equipo'
EVENTO_MOSTRAR = 'Local\\FactuPOSPrint_Mostrar'
EVENTO_FIN = 'Local\\FactuPOSPrint_FinVigilante'

NO_SE_DISTINGUE = ('Lo cerraron a la fuerza (Administrador de tareas o taskkill) o se cayó sin dejar error: '
                   'no se puede distinguir.')


def _leer(ruta, defecto):
    try:
        with open(ruta, 'r', encoding='utf-8') as f:
            return json.load(f)
    except Exception:
        return defecto


def _guardar(ruta, dato):
    """Atómico: un corte de luz a media escritura no deja el archivo por la mitad."""
    tmp = '%s.%s.tmp' % (ruta, threading.get_ident())
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(dato, f, ensure_ascii=False)
        f.flush()
        os.fsync(f.fileno())
    for intento in range(5):
        try:
            os.replace(tmp, ruta)
            return
        except PermissionError:     # Windows: el antivirus lo tiene abierto un instante
            time.sleep(0.1)
    os.replace(tmp, ruta)


def _fecha(t):
    """Hora local con su zona (el servidor la guarda como timestamptz)."""
    return datetime.fromtimestamp(t).astimezone().isoformat(timespec='seconds')


def analizar_anterior(vivo, arranque_equipo, fallo='', instalando=False):
    """¿Cómo terminó la corrida anterior? → (motivo, detalle) o None si ya quedó anotado o no hubo.
    `arranque_equipo` = momento en que prendió Windows."""
    if not vivo or vivo.get('cerrado'):
        return None
    if instalando:
        return 'actualizacion', 'Se instaló el programa encima.'
    if fallo.strip():
        return 'falla', fallo.strip()[-DETALLE_MAX:]
    ultimo = float(vivo.get('vivo') or 0)
    previo = str(vivo.get('ultimo_error') or '')
    if arranque_equipo and arranque_equipo > ultimo - 5:
        return 'equipo_apagado', 'La computadora se apagó o reinició sin cerrar el programa (corte de luz, botón o bloqueo).'
    detalle = NO_SE_DISTINGUE
    if previo:
        detalle += '\nÚltimo error anotado antes del cierre:\n' + previo
    return 'inesperado', detalle[:DETALLE_MAX]


def puede_reabrir(veces, ahora):
    """→ (sí/no, lista de reaperturas recientes)"""
    recientes = [t for t in veces if 0 <= ahora - t < REAPERTURAS_SEG]
    return len(recientes) < REAPERTURAS_MAX, recientes


class Bitacora:
    def __init__(self, carpeta, version, datos, clave, log, arranque_equipo=None, url=URL_BITACORA):
        """datos() → {'equipo_id', 'equipo', 'empresa'}"""
        self.version = version
        self._datos, self._clave, self._log, self._url = datos, clave, log, url
        self._arranque = arranque_equipo
        r = lambda n: os.path.join(carpeta, n)
        self.f_vivo, self.f_hist, self.f_envio = r('vivo.json'), r('bitacora.jsonl'), r('bitacora_envio.json')
        self.f_fallo, self.f_inst = r('fallo.txt'), r('instalando.marca')
        self._lock = threading.RLock()
        self._envio_lock = threading.Lock()
        self._vivo = {}
        self._fallo = None

    # ── anotar ──
    def anotar(self, evento, motivo, detalle='', ultima_vivo=None, version=None, ocurrio=None):
        try:
            usuario = getpass.getuser()
        except Exception:
            usuario = ''
        ren = {'evento_id': uuid.uuid4().hex, 'evento': evento, 'motivo': motivo, 'detalle': str(detalle or '')[:DETALLE_MAX],
               'usuario_so': usuario[:80], 'version': version or self.version, 'ocurrio': _fecha(ocurrio or time.time()),
               'ultima_vivo': _fecha(ultima_vivo) if ultima_vivo else None}
        with self._lock:
            try:
                with open(self.f_hist, 'a', encoding='utf-8') as f:
                    f.write(json.dumps(ren, ensure_ascii=False) + '\n')
                pend = _leer(self.f_envio, [])
                pend.append(ren)
                _guardar(self.f_envio, pend[-ENVIO_MAX:])
            except Exception as e:
                self._log.warning('Bitácora: no se pudo anotar (%s)' % e)
        return ren

    def abrir(self, motivo):
        """Al arrancar: anota cómo terminó la vez anterior, si no se supo, y esta apertura."""
        anterior = _leer(self.f_vivo, {})
        instalando = os.path.exists(self.f_inst)
        try:
            with open(self.f_fallo, 'r', encoding='utf-8', errors='replace') as f:
                fallo = f.read()
        except Exception:
            fallo = ''
        fin = analizar_anterior(anterior, self._arranque() if self._arranque else None, fallo, instalando)
        if fin:
            t = float(anterior.get('vivo') or 0) or None
            self.anotar('cerro', fin[0], fin[1], ultima_vivo=t, version=anterior.get('version'), ocurrio=t)
        if (anterior.get('motivo') == 'actualizacion' and motivo != 'reabierto') or instalando:
            motivo = 'actualizacion'
        if instalando:
            try:
                os.remove(self.f_inst)
            except OSError:
                pass
        self.anotar('abrio', motivo)
        ahora = time.time()
        self._vivo = {'pid': os.getpid(), 'inicio': ahora, 'vivo': ahora, 'version': self.version, 'cerrado': False}
        self._escribir_vivo()
        try:
            self._fallo = open(self.f_fallo, 'w', encoding='utf-8')
            faulthandler.enable(self._fallo)
        except Exception as e:
            self._log.warning('Bitácora: sin rastro de caídas (%s)' % e)
        self._recortar()
        threading.Thread(target=self._latir, daemon=True).start()
        threading.Thread(target=self._enviar_siempre, daemon=True).start()

    def cerrar(self, motivo, detalle='', reabrir=False):
        """Solo cuenta el PRIMER motivo: al apagar Windows también se destruye la ventana."""
        with self._lock:
            if self._vivo.get('cerrado'):
                return False
            ahora = time.time()
            self._vivo.update(vivo=ahora, cerrado=True, motivo=motivo, reabrir=bool(reabrir))
            self._escribir_vivo()
            self.anotar('cerro', motivo, detalle, ultima_vivo=ahora)
            return True

    def seguir(self):
        """El cierre no se concretó (falló la actualización): la app sigue viva."""
        with self._lock:
            self._vivo.update(cerrado=False, vivo=time.time())
            self._vivo.pop('motivo', None)
            self._escribir_vivo()

    def error(self, texto):
        """Error que NO cierra la app: se guarda por si después se cae."""
        with self._lock:
            self._vivo['ultimo_error'] = ('%s\n%s' % (_fecha(time.time()), texto))[-2000:]
            self._escribir_vivo()

    def _escribir_vivo(self):
        try:
            _guardar(self.f_vivo, self._vivo)
        except Exception as e:
            self._log.warning('Bitácora: no se pudo guardar vivo.json (%s)' % e)

    def _latir(self):
        while True:
            time.sleep(LATIDO)
            with self._lock:
                if self._vivo.get('cerrado'):
                    continue
                self._vivo['vivo'] = time.time()
                self._pasar_fallo()
                self._escribir_vivo()

    def _pasar_fallo(self):
        """faulthandler también anota excepciones de Windows que el programa sí resolvió. Si un minuto después sigue
        vivo, no fue una caída: pasa a «último error» para no culparla de un cierre que no causó."""
        try:
            if self._fallo and os.path.getsize(self.f_fallo):
                with open(self.f_fallo, 'r', encoding='utf-8', errors='replace') as f:
                    self._vivo['ultimo_error'] = f.read()[-2000:]
                self._fallo.seek(0)
                self._fallo.truncate()
        except Exception:
            pass

    def _recortar(self):
        try:
            with open(self.f_hist, 'r', encoding='utf-8', errors='replace') as f:
                ren = f.readlines()
            if len(ren) > RENGLONES_MAX:
                with open(self.f_hist, 'w', encoding='utf-8') as f:
                    f.writelines(ren[-RENGLONES_MAX:])
        except Exception:
            pass

    # ── mandar ──
    def enviar(self, timeout=15):
        """→ cuántos quedaron pendientes. Repetir un envío no duplica: el servidor reconoce el evento_id."""
        with self._envio_lock:
            with self._lock:
                lote = _leer(self.f_envio, [])[:50]
            if not lote:
                return 0
            cuerpo = dict(self._datos(), app='print', plataforma='windows', eventos=lote)
            req = urllib.request.Request(self._url, data=json.dumps(cuerpo).encode('utf-8'), method='POST',
                                         headers={'Content-Type': 'application/json', 'X-App-Clave': self._clave})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                listos = set(json.loads(r.read().decode('utf-8')).get('listos') or [])
            with self._lock:
                quedan = [e for e in _leer(self.f_envio, []) if e.get('evento_id') not in listos]
                _guardar(self.f_envio, quedan)
            return len(quedan)

    def enviar_corto(self, tope=3):
        """Al cerrar: un intento, sin hacer esperar. Si no llega, sale en la próxima apertura."""
        t = threading.Thread(target=self._intentar, daemon=True)
        t.start()
        t.join(tope)

    def _intentar(self):
        try:
            return self.enviar()
        except Exception as e:
            self._log.info('Bitácora: se manda después (%s)' % e)
            return -1

    def _enviar_siempre(self):
        antes = None
        while True:
            quedan = self._intentar()
            if quedan and quedan > 0 and quedan != antes:
                antes = quedan
                continue
            antes = None
            time.sleep(ENVIO_CADA)

    # ── errores ──
    def capturar_errores(self):
        def principal(tipo, valor, tb):
            texto = ''.join(traceback.format_exception(tipo, valor, tb))
            self._log.error('El programa se cae por un error:\n' + texto)
            self.cerrar('falla', texto[-DETALLE_MAX:], reabrir=True)
            self.enviar_corto()

        def en_hilo(args):
            if args.exc_type is SystemExit:
                return
            texto = ''.join(traceback.format_exception(args.exc_type, args.exc_value, args.exc_traceback))
            self._log.error('Error en segundo plano:\n' + texto)
            self.error(texto)

        sys.excepthook = principal
        threading.excepthook = en_hilo

    def error_de_ventana(self, tipo, valor, tb):
        """Tk: report_callback_exception. La ventana sigue; antes esto se perdía."""
        texto = ''.join(traceback.format_exception(tipo, valor, tb))
        self._log.error('Error en la ventana:\n' + texto)
        self.error(texto)


# ───────────────────────── Windows ─────────────────────────
def arranque_de_windows():
    import ctypes
    f = ctypes.windll.kernel32.GetTickCount64
    f.restype = ctypes.c_ulonglong
    return time.time() - f() / 1000.0


def _lanzar(args):
    """Otro proceso del mismo .exe. Sin _MEIPASS2: si la hereda, usa la carpeta temporal de ESTE proceso, que se
    borra al salir."""
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith('_MEI')}
    return subprocess.Popen([sys.executable] + args, cwd=os.path.dirname(sys.executable), env=env, close_fds=True,
                            creationflags=0x00000008 | 0x00000200)     # DETACHED_PROCESS | NEW_PROCESS_GROUP


class CopiaUnica:
    """Una sola copia: dos copias son dos conexiones con las mismas colas."""

    def __init__(self):
        self._handles = []

    def _tomar(self, nombre):
        """True = es nuestro."""
        import pywintypes
        import win32api
        import win32event
        try:
            h = win32event.CreateMutex(None, False, nombre)
        except pywintypes.error:        # existe y es de otro usuario
            return False
        if win32api.GetLastError() == 183:      # ERROR_ALREADY_EXISTS
            h.Close()
            return False
        self._handles.append(h)
        return True

    def entrar(self, oculto):
        """'ok' · 'mostrada' (ya corría en esta sesión: se le pidió mostrarse) · 'otro_usuario'"""
        if not self._tomar(MUTEX_SESION):
            if not oculto:
                self._pedir_mostrar()
            return 'mostrada'
        while not self._tomar(MUTEX_EQUIPO):
            if not oculto:
                return 'otro_usuario'
            time.sleep(10)      # otro usuario de Windows la tiene: se espera a que salga
        import win32event
        self._mostrar = win32event.CreateEvent(None, False, False, EVENTO_MOSTRAR)
        return 'ok'

    @staticmethod
    def _pedir_mostrar():
        import win32event
        try:
            h = win32event.OpenEvent(0x0002, False, EVENTO_MOSTRAR)     # EVENT_MODIFY_STATE
            win32event.SetEvent(h)
        except Exception:
            pass

    def pidieron_mostrar(self):
        import win32event
        return win32event.WaitForSingleObject(self._mostrar, 0) == 0


class Vigilante:
    """Lado de la app: enciende al vigilante y lo apaga antes de una actualización."""

    def __init__(self, log):
        self._log = log
        self._proc = None
        self._fin = None

    def encender(self):
        if not getattr(sys, 'frozen', False):
            return
        try:
            import win32event
            self._fin = win32event.CreateEvent(None, True, False, EVENTO_FIN)
            win32event.ResetEvent(self._fin)
            self._proc = _lanzar(['--vigilar', str(os.getpid())])
        except Exception as e:
            self._log.warning('No se pudo encender el vigilante (%s)' % e)

    def apagar(self, espera=15):
        """Mientras corra, Windows no deja reemplazar el .exe."""
        if not self._proc:
            return
        try:
            import win32event
            win32event.SetEvent(self._fin)
            self._proc.wait(espera)
        except subprocess.TimeoutExpired:
            subprocess.call(['taskkill', '/F', '/T', '/PID', str(self._proc.pid)], creationflags=0x08000000)
        except Exception as e:
            self._log.warning('Vigilante: %s' % e)
        self._proc = None


def vigilar(pid, carpeta):
    """Proceso aparte (--vigilar PID): espera a que la app termine y la reabre si no la cerró nadie."""
    import win32api
    import win32event
    try:
        fin = win32event.OpenEvent(0x00100000, False, EVENTO_FIN)       # SYNCHRONIZE
        app = win32api.OpenProcess(0x00100000, False, pid)
    except Exception:
        return
    if win32event.WaitForMultipleObjects([fin, app], False, 0xFFFFFFFF) == 0:
        return
    time.sleep(ESPERA_REABRIR)
    if win32api.GetSystemMetrics(0x2000):                               # SM_SHUTTINGDOWN
        return
    if os.path.exists(os.path.join(carpeta, 'instalando.marca')):
        return
    vivo = _leer(os.path.join(carpeta, 'vivo.json'), {})
    if vivo.get('cerrado') and not vivo.get('reabrir'):
        return
    f = os.path.join(carpeta, 'reaperturas.json')
    ok, veces = puede_reabrir(_leer(f, []), time.time())
    if not ok:
        return
    try:
        _guardar(f, veces + [time.time()])
    except Exception:
        return          # sin poder contar no se reabre: podría quedar en bucle
    _lanzar(['--hidden', '--reabierto'])


def escuchar_apagado(al_apagar, log):
    """Ventana invisible que recibe WM_ENDSESSION (apagar, reiniciar o cerrar sesión de Windows)."""
    def hilo():
        try:
            import win32api
            import win32gui

            def fin(hwnd, msg, wparam, lparam):
                if wparam:
                    sesion = (lparam & 0xFFFFFFFF) & 0x80000000
                    al_apagar('Cierre de sesión de Windows.' if sesion else 'Apagado o reinicio de Windows.')
                return 0

            wc = win32gui.WNDCLASS()
            wc.lpszClassName = 'FactuPOSPrintApagado'
            wc.hInstance = win32api.GetModuleHandle(None)
            wc.lpfnWndProc = {0x0011: lambda *a: 1, 0x0016: fin}     # WM_QUERYENDSESSION · WM_ENDSESSION
            win32gui.CreateWindow(win32gui.RegisterClass(wc), 'FactuPOS Print', 0, 0, 0, 0, 0, 0, 0, wc.hInstance, None)
            win32gui.PumpMessages()
        except Exception as e:
            log.warning('Sin aviso de apagado de Windows (%s)' % e)
    threading.Thread(target=hilo, daemon=True).start()


def asegurar_arranque(log):
    """Instalaciones viejas sin «arrancar con Windows»: se pone para este usuario, sin pedir administrador."""
    if not getattr(sys, 'frozen', False):
        return
    import winreg
    ruta, nombre = r'Software\Microsoft\Windows\CurrentVersion\Run', 'FactuPOS Print'
    for raiz, vista in ((winreg.HKEY_LOCAL_MACHINE, winreg.KEY_WOW64_64KEY),
                        (winreg.HKEY_LOCAL_MACHINE, winreg.KEY_WOW64_32KEY), (winreg.HKEY_CURRENT_USER, 0)):
        try:
            with winreg.OpenKey(raiz, ruta, 0, winreg.KEY_READ | vista) as k:
                winreg.QueryValueEx(k, nombre)
                return
        except OSError:
            continue
    try:
        with winreg.CreateKey(winreg.HKEY_CURRENT_USER, ruta) as k:
            winreg.SetValueEx(k, nombre, 0, winreg.REG_SZ, '"%s" --hidden' % sys.executable)
        log.info('Se puso a arrancar con Windows (faltaba)')
    except OSError as e:
        log.warning('No se pudo poner a arrancar con Windows (%s)' % e)


def asegurar_acceso_directo(log):
    """Mientras el programa esté abierto tiene que haber un acceso directo a él en el escritorio (el de este usuario o
    el de todos): si lo borran, se vuelve a crear (#4830). Se mira a dónde apunta y no el nombre: renombrado no se duplica."""
    if not getattr(sys, 'frozen', False):
        return

    def buscar_o_crear(wsh, carpetas):
        """→ ruta del acceso directo que hay, o del que se acaba de crear"""
        exe = os.path.basename(sys.executable).lower()
        for carpeta in carpetas:
            for n in (os.listdir(carpeta) if os.path.isdir(carpeta) else ()):
                if not n.lower().endswith('.lnk'):
                    continue
                ruta = os.path.join(carpeta, n)
                try:
                    destino = wsh.CreateShortcut(ruta).TargetPath
                except Exception:
                    continue        # un acceso directo dañado de otro programa
                if os.path.basename(destino).lower() == exe:
                    return ruta
        ruta = os.path.join(carpetas[0], 'FactuPOS Print.lnk')
        acceso = wsh.CreateShortcut(ruta)
        acceso.TargetPath = sys.executable
        acceso.WorkingDirectory = os.path.dirname(sys.executable)
        acceso.Save()
        log.info('Se creó el acceso directo en el escritorio (faltaba)')
        return ruta

    def cuidar():
        ruta = fallo = None
        try:
            import pythoncom
            import win32com.client
            from win32com.shell import shell, shellcon
            pythoncom.CoInitialize()
            wsh = win32com.client.Dispatch('WScript.Shell')
        except Exception as e:
            log.warning('No se puede cuidar el acceso directo del escritorio (%s)' % e)
            return
        while True:
            try:
                if not ruta or not os.path.exists(ruta):
                    ruta = buscar_o_crear(wsh, [shell.SHGetFolderPath(0, c, None, 0) for c in
                                                (shellcon.CSIDL_DESKTOPDIRECTORY, shellcon.CSIDL_COMMON_DESKTOPDIRECTORY)])
                fallo = None
            except Exception as e:
                if str(e) != fallo:     # el mismo error no se repite en el registro cada 30 segundos
                    fallo = str(e)
                    log.warning('No se pudo revisar el acceso directo del escritorio (%s)' % e)
            time.sleep(REVISAR_ACCESO)
    threading.Thread(target=cuidar, daemon=True).start()
