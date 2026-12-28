#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
print_soporte.py — #5019: FactuPOS Print instala FactuPOS Soporte (control remoto) donde falta, si la persona acepta, y pone la
versión firmada donde hay una vieja. SOLO WINDOWS, igual que print_vigilante.py.

  No está            → ventanita; se instala solo si dicen que sí
  Está, es vieja     → sin ventanita; Windows pide permiso esa única vez y conserva el ID
  Está, es la nueva  → nada: trae su propio actualizador (#4461), que además quita cualquier Soporte viejo y conserva su ID
  Hay un RustDesk y no se sabe si es nuestro → no se instala otro al lado; queda anotado

«Está» = en cualquier carpeta, de 32 o de 64 bits y con cualquiera de los nombres que tuvo. Print solo mira: el que quita es el
actualizador, que corre como sistema. Después se comprueba que quedó uno solo y con el mismo ID; si no, se anota.

Print corre como usuario y su carpeta la puede cambiar cualquiera: NUNCA se eleva a sí mismo. Baja el .msi, comprueba la huella y la
firma de Soporte Real con el archivo trabado, y se lo da a Windows, que pide el permiso mostrando quién lo firmó.
El interruptor está en el sitio («print» dentro de Factupos-Actualizacion.json). Apagado, ilegible o sin internet = no se hace nada.
Nada de esto toca la impresión: corre en su propio hilo y cualquier error se anota y se deja.
"""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import tkinter as tk
import urllib.request

BASE = 'https://soportereal.com/software/factupos-app/windows/'
MANIFIESTO = BASE + 'Factupos-Actualizacion.json'
INSTALADOR = BASE + 'Factupos-SoporteRemoto.msi'
FIRMANTE = 'Soporte Real S.R.L.'            # titular del certificado, exacto (el mismo que exige el actualizador)
PREGUNTA = '¿Desea instalar FactuPOS Remoto para recibir soporte?'
APP = 'Soporte Remoto Factupos'
SERVIDOR = 'remote.factupos.com'
COMUN = 'RustDesk'                          # el programa común: es nuestro solo si apunta a nuestro servidor
# Los mismos nombres que busca el actualizador (Limpieza.cs, en rustdesk-srl)
ANTERIORES = ('Soporte Remoto SRL', 'SoporteReal', 'Soporte Real', 'RusDeskSRL', 'RusDesKSRL', 'RuskDesk-SRL', 'Factupos_Remote_Desktop')
AL_ABRIR = 600                              # recién abierta no se pregunta: están empezando a trabajar
CADA = 6 * 3600
OCUPADO = 300                               # si está imprimiendo o en una sesión, se vuelve a mirar
QUIETO = 120                                # sin imprimir hace este rato
DIAS_NO = 30
TOPE = 120 * 1024 * 1024
COMPROBAR = 900                             # lo que se espera a que el actualizador quite el viejo
SIN_VENTANA = 0x08000000


class Parar(Exception):
    pass


def _programas():
    return os.environ.get('ProgramW6432') or os.environ.get('ProgramFiles') or 'C:\\Program Files'


def _del_exe(t):
    """La carpeta de «"C:\\x\\y.exe" --algo» o «C:\\x\\y.exe,0»."""
    t = t if isinstance(t, str) else ''
    f = t.lower().find('.exe')
    return os.path.dirname(t[:f + 4].strip().lstrip('"')) if f > 0 else ''


def _nuestro(nombre):
    """El RustDesk común, ¿apunta a nuestro servidor? Se mira la configuración de este usuario, que es la que se puede leer."""
    if nombre != COMUN:
        return True
    try:
        with open(os.path.join(os.environ.get('APPDATA', ''), COMUN, 'config', COMUN + '2.toml'), encoding='utf-8', errors='replace') as f:
            return SERVIDOR in f.read().lower()
    except OSError:
        return False


def instalados():
    """→ [(nombre, carpeta, ¿nuestro?)] sin repetir: registro de 64 y de 32 bits, servicios y Archivos de programa."""
    import winreg
    nombres = (APP,) + ANTERIORES + (COMUN,)
    casas = [c for c in {os.environ.get(v) for v in ('ProgramW6432', 'ProgramFiles', 'ProgramFiles(x86)')} if c]
    halla = {}

    def suma(nombre, carpeta):
        carpeta = os.path.normpath(carpeta.strip().strip('"')) if carpeta and carpeta.strip() else ''
        if carpeta and os.path.isfile(os.path.join(carpeta, nombre + '.exe')):
            halla.setdefault(carpeta.lower(), (nombre, carpeta, _nuestro(nombre)))

    def dato(k, n):
        try:
            v = winreg.QueryValueEx(k, n)[0]
            return v if isinstance(v, str) else ''
        except OSError:
            return ''
    raiz = r'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    for vista in (winreg.KEY_WOW64_64KEY, winreg.KEY_WOW64_32KEY):
        try:
            k = winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, raiz, 0, winreg.KEY_READ | vista)
        except OSError:
            continue
        with k:
            for i in range(winreg.QueryInfoKey(k)[0]):
                try:
                    clave = winreg.EnumKey(k, i)
                    c = winreg.OpenKey(k, clave, 0, winreg.KEY_READ | vista)
                except OSError:
                    continue
                with c:
                    visto = dato(c, 'DisplayName')
                    nombre = next((n for n in nombres if n.lower() in (clave.lower(), visto.lower())), APP if visto == 'FactuPOS Soporte' else '')
                    if nombre:
                        suma(nombre, dato(c, 'InstallLocation') or _del_exe(dato(c, 'DisplayIcon')))
    for n in nombres:
        try:
            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r'SYSTEM\CurrentControlSet\Services' + '\\' + n) as k:
                suma(n, _del_exe(dato(k, 'ImagePath')))
        except OSError:
            pass
        for c in casas:
            suma(n, os.path.join(c, n))
    return list(halla.values())


def situacion():
    """'nuevo' (con actualizador) · 'viejo' (cualquiera nuestro) · 'no' · 'otro' (un RustDesk que no se sabe nuestro: no se toca)"""
    hay = instalados()
    if any(n for n in hay if n[2]):
        return 'nuevo' if os.path.exists(os.path.join(_programas(), 'FactuPOS Actualizacion', 'FactuPOS-Actualizacion.exe')) else 'viejo'
    return 'otro' if hay else 'no'


def su_id(hay=None):
    """El ID del Soporte nuestro que está andando (o del primero que conteste). '' = no se supo."""
    hay = [h for h in (instalados() if hay is None else hay) if h[2]]

    def corre(orden):
        try:
            return subprocess.run(orden, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=15,
                                  creationflags=SIN_VENTANA).stdout.decode('ascii', 'replace').strip()
        except (OSError, subprocess.SubprocessError):
            return ''
    hay.sort(key=lambda h: 'RUNNING' not in corre(['sc', 'query', h[0]]))
    for n, c, _ in hay:
        v = corre([os.path.join(c, n + '.exe'), '--get-id'])
        if 6 <= len(v) <= 12 and v.isdigit():
            return v
    return ''


def sirve_este_windows():
    """El instalador es de 64 bits y pide Windows 10 o más nuevo."""
    v = sys.getwindowsversion()
    return getattr(v, 'platform_version', v)[0] >= 10 and 'AMD64' in (os.environ.get('PROCESSOR_ARCHITEW6432'), os.environ.get('PROCESSOR_ARCHITECTURE'))


def le_toca(m, equipo):
    """«equipos» = huellas de los elegidos; «porcentaje» = cuántos de cada 100. Lo que falte vale cero."""
    p = m.get('print')
    if not isinstance(p, dict) or p.get('activo') is not True:
        return False
    h = hashlib.sha256(('print:' + equipo).encode()).digest()
    if isinstance(p.get('equipos'), list) and h.hex() in p['equipos']:
        return True
    n = p.get('porcentaje')
    return type(n) is int and (h[0] * 256 + h[1]) % 100 < n


def en_sesion():
    """¿Hay alguien de soporte conectado? Esa ventana (--cm) corre con el usuario. Si no se puede saber, se espera."""
    import pythoncom
    import win32com.client
    pythoncom.CoInitialize()
    try:
        q = 'SELECT CommandLine FROM Win32_Process WHERE ' + ' OR '.join("Name = '%s.exe'" % n for n in (APP,) + ANTERIORES + (COMUN,))
        return any('--cm' in (p.CommandLine or '') for p in win32com.client.GetObject('winmgmts:').ExecQuery(q))
    except Exception:
        return True
    finally:
        pythoncom.CoUninitialize()


def firmado_por(ruta):
    """Titular de la firma si es válida; si no, por qué no."""
    orden = ("$ErrorActionPreference='Stop'; $s = Get-AuthenticodeSignature -LiteralPath $env:FP_MSI; if ($s.Status -eq 'Valid') "
             "{ $s.SignerCertificate.GetNameInfo('SimpleName', $false) } else { 'firma ' + $s.Status }")
    ps = os.path.join(os.environ.get('SystemRoot', 'C:\\Windows'), 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')
    # Sin PSModulePath: si viene de un PowerShell 7, este no puede cargar sus propios módulos y nada saldría firmado
    env = dict({k: v for k, v in os.environ.items() if k.upper() != 'PSMODULEPATH'}, FP_MSI=ruta)
    r = subprocess.run([ps, '-NoProfile', '-NonInteractive', '-Command', orden], env=env, stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120, creationflags=SIN_VENTANA)
    return r.stdout.decode('utf-8', 'replace').strip() or 'no se pudo revisar: ' + r.stderr.decode('utf-8', 'replace').strip()[:200]


def bajar_e_instalar(huella):
    """→ código de msiexec. Parar si lo bajado no es el instalador nuestro."""
    import win32con
    import win32file
    d = tempfile.mkdtemp(prefix='fp-soporte-')
    f = os.path.join(d, 'FactuPOS-Soporte.msi')
    try:
        try:
            with urllib.request.urlopen(INSTALADOR, timeout=60) as r, open(f, 'wb') as s:
                n = 0
                for t in iter(lambda: r.read(1 << 16), b''):
                    n += len(t)
                    if n > TOPE:
                        raise Parar('el instalador es demasiado grande')
                    s.write(t)
        except OSError as e:
            raise Parar('no se pudo descargar (%s)' % e)
        # Trabado hasta el final: se puede leer, no cambiar. Lo que se comprueba es lo que se instala
        traba = win32file.CreateFile(f, win32con.GENERIC_READ, win32con.FILE_SHARE_READ, None, win32con.OPEN_EXISTING, 0, None)
        try:
            h = hashlib.sha256()
            with open(f, 'rb') as a:
                for t in iter(lambda: a.read(1 << 20), b''):
                    h.update(t)
            if h.hexdigest() != huella:
                raise Parar('la huella no coincide')
            quien = firmado_por(f)
            if quien != FIRMANTE:
                raise Parar('no lleva la firma de Soporte Real (%s)' % quien)
            msi = os.path.join(os.environ.get('SystemRoot', 'C:\\Windows'), 'System32', 'msiexec.exe')
            return subprocess.run([msi, '/i', f, '/passive', '/norestart'], stdin=subprocess.DEVNULL, timeout=1800).returncode
        finally:
            traba.Close()
    finally:
        shutil.rmtree(d, ignore_errors=True)


class Ventanita:
    """No toma el teclado: un lector de códigos o un Enter de la caja no puede contestar por la persona."""

    def __init__(self, root):
        self.root, self.w = root, None
        self.listo = threading.Event()
        self.si = False

    def preguntar(self):
        """Desde el hilo: → True solo si apretaron «Sí, instalar». Cerrarla es que no."""
        self.root.after(0, self._abrir)
        self.listo.wait()
        return self.si

    def _abrir(self):
        try:
            w = self.w = tk.Toplevel(self.root, bg='white', takefocus=0)
            w.title('FactuPOS Print')
            w.resizable(False, False)
            w.attributes('-topmost', True)
            w.protocol('WM_DELETE_WINDOW', lambda: self._contestar(False))
            self.texto = tk.Label(w, text=PREGUNTA, bg='white', fg='#1f2937', font=('Segoe UI', 13), wraplength=400, justify='left')
            self.texto.pack(padx=20, pady=(20, 14), anchor='w')
            self.botones = tk.Frame(w, bg='white')
            self.botones.pack(padx=20, pady=(0, 18), anchor='e')
            b = dict(font=('Segoe UI', 12), relief='flat', bd=0, padx=16, pady=7, takefocus=0, cursor='hand2')
            self.b_no = tk.Button(self.botones, text='Ahora no', bg='#e5e7eb', fg='#1f2937', command=lambda: self._contestar(False), **b)
            self.b_si = tk.Button(self.botones, text='Sí, instalar', bg='#1a4d80', fg='white', command=lambda: self._contestar(True), **b)
            self.b_no.pack(side='left', padx=(0, 10))
            self.b_si.pack(side='left')
            w.update_idletasks()
            w.geometry('+%d+%d' % (w.winfo_screenwidth() - w.winfo_reqwidth() - 30, w.winfo_screenheight() - w.winfo_reqheight() - 90))
        except Exception:
            self._contestar(False)
            raise

    def _contestar(self, si):
        if self.listo.is_set():
            return
        self.si = si
        if si:
            self.botones.pack_forget()
            self.texto.config(text='Descargando FactuPOS Remoto…\nDespués, Windows le va a pedir permiso.')
        else:
            self._cerrar()
        self.listo.set()

    def avisar(self, t):
        def _():
            self.texto.config(text=t)
            self.w.protocol('WM_DELETE_WINDOW', self._cerrar)
            self.w.after(15000, self._cerrar)
        self.root.after(0, _)

    def _cerrar(self):
        if self.w:
            self.w.destroy()
            self.w = None


class Soporte:
    def __init__(self, root, carpeta, equipo, ocupado, movidas, anotar, log, despues=None):
        """equipo() → id · ocupado() → ¿imprimiendo? · movidas() → cuántas van · anotar(motivo, detalle) · despues() al quedar instalado"""
        self.root, self.equipo, self.ocupado, self.movidas = root, equipo, ocupado, movidas
        self.anotar, self.log, self.despues = anotar, log, despues
        self.archivo = os.path.join(carpeta, 'soporte.json')

    def encender(self):
        threading.Thread(target=self._siempre, daemon=True).start()

    def _siempre(self):
        time.sleep(AL_ABRIR)
        while True:
            try:
                espera = OCUPADO if self.revisar() == 'ocupado' else CADA
            except Exception as e:
                self.log.info('Soporte: se deja para después (%s)' % e)
                espera = CADA
            time.sleep(espera)

    def _leer(self):
        try:
            with open(self.archivo, encoding='utf-8') as f:
                d = json.load(f)
            return d if isinstance(d, dict) else {}
        except (OSError, ValueError):
            return {}

    def _guardar(self, **k):
        d = dict(self._leer(), **k)
        with open(self.archivo + '.tmp', 'w', encoding='utf-8') as f:
            json.dump(d, f)
        os.replace(self.archivo + '.tmp', self.archivo)

    def _libre(self):
        n = self.movidas()
        time.sleep(QUIETO)
        return not self.ocupado() and self.movidas() == n and not en_sesion()

    def _comprobar(self, antes, espera):
        """Que haya quedado uno solo y con el mismo ID. Se anota solo si no."""
        fin = time.time() + espera
        while True:
            hay = [h for h in instalados() if h[2]]
            ahora = su_id(hay)
            if len(hay) == 1 and ahora == antes:
                break
            if time.time() >= fin:
                if len(hay) > 1:
                    self.anotar('quedaron_dos', ' · '.join(h[1] for h in hay))
                if ahora != antes:
                    self.anotar('cambio_id', 'Antes %s, ahora %s' % (antes, ahora or 'no contesta'))
                break
            time.sleep(15)
        self._guardar(antes='')

    def revisar(self):
        """Una vuelta. Devuelve en qué quedó (para las pruebas y para saber cuándo volver)."""
        d = self._leer()
        if d.get('antes'):
            self._comprobar(d['antes'], 0)                  # quedó sin comprobar: se apagó o se cerró a mitad
        s = situacion()
        if s == 'nuevo' or not sirve_este_windows():
            return s
        if float(d.get('hasta') or 0) > time.time():
            return 'esperando'
        with urllib.request.urlopen(MANIFIESTO, timeout=20) as r:
            m = json.loads(r.read(65536).decode('utf-8'))
        if not le_toca(m, self.equipo()):
            return 'no le toca'
        version, huella = str(m['version']), str(m['sha256']).lower()
        if d.get('hecha') == version:
            return 'hecha'
        if s == 'otro':
            if not d.get('otro'):
                self._guardar(otro=True)
                self.anotar('otro_programa', 'Hay un RustDesk que no se sabe si es nuestro: %s' % ', '.join(h[1] for h in instalados()))
            return s
        if not self._libre():
            return 'ocupado'
        # Se guarda ANTES de preguntar: si no se puede guardar, tampoco se pregunta (si no, preguntaría a cada rato)
        self._guardar(hasta=time.time() + DIAS_NO * 86400)
        v = None
        antes = su_id() if s == 'viejo' else ''
        if s == 'no':
            v = Ventanita(self.root)
            if not v.preguntar():
                self.anotar('rechazo', 'Dijo que no a: ' + PREGUNTA)
                return 'rechazo'
            self.anotar('acepto', 'Dijo que sí a: %s (versión %s)' % (PREGUNTA, version))
        try:
            c = bajar_e_instalar(huella)
        except Exception as e:
            c = str(e)
            if not isinstance(e, Parar):
                self.log.info('Soporte: %r' % e)
            self._guardar(hasta=time.time() + 86400)        # no fue la persona: mañana se prueba otra vez
        if c in (0, 3010, 1641) and situacion() in ('nuevo', 'viejo'):
            self._guardar(hecha=version, hasta=0)
            q = 'instalado' if s == 'no' else 'actualizado'
            self.anotar(q, 'Versión %s' % version)
            if v:
                v.avisar('Listo: FactuPOS Remoto quedó instalado.')
            if antes:
                self._guardar(antes=antes)
                self._comprobar(antes, COMPROBAR)
            if self.despues:
                self.despues()
            return q
        q = 'sin_permiso' if c in (1602, 1625, 1925) else 'no_se_instalo'
        self.anotar(q, 'Windows terminó con %s' % c if isinstance(c, int) else c)
        if v:
            v.avisar('No se instaló FactuPOS Remoto.\nFactuPOS Print sigue funcionando igual.')
        return q
