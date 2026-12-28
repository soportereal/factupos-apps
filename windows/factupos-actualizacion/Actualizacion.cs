// FactuPOS Actualización (#5019) — mantiene al día FactuPOS Soporte (RustDesk) en Windows.
//   (sin nada)      lo que corre la tarea del sistema: mira si hay versión nueva y, si todo está bien, la instala
//   --instalar      se copia a Archivos de programa y crea la tarea (pide administrador una vez)
//   --desinstalar   quita la tarea y sus archivos
//   --ahora         como sin nada, pero a cualquier hora; solo sirve a un administrador, desde la carpeta instalada
// NO recibe direcciones, archivos ni comandos. NO instala Soporte donde no está. Ante cualquier duda, no hace nada.
// C# 5: lo compila el csc que trae Windows. Un solo archivo, sin piezas sueltas que haya que firmar aparte.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Management;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Security.Principal;
using System.ServiceProcess;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using Microsoft.Win32;

[assembly: AssemblyTitle("FactuPOS Actualización")]
[assembly: AssemblyProduct("FactuPOS Actualización")]
[assembly: AssemblyCompany("Soporte Real S.R.L.")]
[assembly: AssemblyVersion("0.1.0.0")]
[assembly: AssemblyFileVersion("0.1.0.0")]

static class Actualizacion
{
    const string Base = "https://soportereal.com/software/factupos-app/windows/";
    const string Manifiesto = Base + "Factupos-Actualizacion.json";
    const string Instalador = Base + "Factupos-SoporteRemoto.msi";
    const string Firmante = "Soporte Real S.R.L.";                 // titular del certificado, exacto; el certificado se renueva, el titular no
    const string Tarea = "FactuPOS Actualizacion";
    const string App = "Soporte Remoto Factupos";                  // APP_NAME: carpeta, .exe y servicio
    static readonly string[] Nombres = { App, "FactuPOS Soporte" }; // cómo sale en «Agregar o quitar programas»
    static readonly string Carpeta = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "FactuPOS Actualizacion");
    static readonly string Exe = Path.Combine(Carpeta, "FactuPOS-Actualizacion.exe");

    class Parar : Exception { public Parar(string m) : base(m) { } }

    static int Main(string[] a)
    {
        string que = a.Length == 0 ? "" : a[0];
        if (a.Length > 1 || !new[] { "", "--instalar", "--desinstalar", "--ahora" }.Contains(que)) return 2;
        if (!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator)) return 5;
        bool nuevo;
        using (var uno = new Mutex(true, "Global\\FactuPOS-Actualizacion", out nuevo))
        {
            if (!nuevo) return 0;
            try
            {
                if (que == "--instalar") Instalar();
                else if (que == "--desinstalar") Desinstalar();
                else
                {
                    if (!string.Equals(Assembly.GetExecutingAssembly().Location, Exe, StringComparison.OrdinalIgnoreCase)) return 3;
                    Revisar(que == "--ahora");
                }
                return 0;
            }
            catch (Parar e) { Anotar(e.Message); return 1; }
            catch (Exception e) { Anotar("ERROR " + e.GetType().Name + ": " + e.Message); return 4; }
        }
    }

    // ── Alta y baja ──
    static void Instalar()
    {
        Directory.CreateDirectory(Carpeta);   // hereda los permisos de Archivos de programa: un usuario normal no escribe
        string yo = Assembly.GetExecutingAssembly().Location;
        if (!string.Equals(yo, Exe, StringComparison.OrdinalIgnoreCase)) File.Copy(yo, Exe, true);
        // Corre como SISTEMA. Un usuario normal la puede arrancar (GR+GX), no cambiar. No acepta parámetros
        string xml = "<?xml version=\"1.0\" encoding=\"UTF-16\"?><Task version=\"1.2\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">"
            + "<RegistrationInfo><Author>Soporte Real S.R.L.</Author><SecurityDescriptor>D:(A;;FA;;;BA)(A;;FA;;;SY)(A;;GRGX;;;AU)</SecurityDescriptor></RegistrationInfo>"
            + "<Triggers><TimeTrigger><Repetition><Interval>PT1H</Interval></Repetition><StartBoundary>2026-01-01T00:07:00</StartBoundary><RandomDelay>PT40M</RandomDelay></TimeTrigger></Triggers>"
            + "<Principals><Principal id=\"A\"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>"
            + "<Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>"
            + "<ExecutionTimeLimit>PT1H</ExecutionTimeLimit><Hidden>true</Hidden></Settings>"
            + "<Actions Context=\"A\"><Exec><Command>\"" + Exe + "\"</Command></Exec></Actions></Task>";
        string f = Path.Combine(Carpeta, "tarea.xml");
        File.WriteAllText(f, xml, Encoding.Unicode);
        int c = Correr(Sistema("schtasks.exe"), "/Create /F /TN \"" + Tarea + "\" /XML \"" + f + "\"", 60);
        File.Delete(f);
        if (c != 0) throw new Parar("no se pudo crear la tarea (" + c + ")");
        using (var k = Vista(true).CreateSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\FactuPOS Actualizacion"))
        {
            k.SetValue("DisplayName", "FactuPOS Actualización"); k.SetValue("Publisher", Firmante);
            k.SetValue("DisplayVersion", Assembly.GetExecutingAssembly().GetName().Version.ToString(3));
            k.SetValue("UninstallString", "\"" + Exe + "\" --desinstalar"); k.SetValue("NoModify", 1); k.SetValue("NoRepair", 1);
        }
        Anotar("instalado");
    }

    static void Desinstalar()
    {
        Correr(Sistema("schtasks.exe"), "/Delete /F /TN \"" + Tarea + "\"", 60);
        Vista(true).DeleteSubKeyTree(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\FactuPOS Actualizacion", false);
        foreach (var f in Directory.GetFiles(Carpeta)) if (!string.Equals(f, Exe, StringComparison.OrdinalIgnoreCase)) File.Delete(f);
        MoveFileEx(Exe, null, 4); MoveFileEx(Carpeta, null, 4);   // el .exe está en uso: Windows lo borra al reiniciar
    }

    // ── Revisar y actualizar ──
    static void Revisar(bool ahora)
    {
        ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;   // TLS 1.2
        var s = Instalada();
        if (s == null) throw new Parar("Soporte no está instalado: no se instala solo");
        Dictionary<string, object> m;
        using (var w = Web()) m = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(w.DownloadString(Manifiesto));
        object v;
        if (!m.TryGetValue("activo", out v) || !(v is bool) || !(bool)v) throw new Parar("apagado desde el panel");
        Version nueva = new Version((string)m["version"]);
        string huella = ((string)m["sha256"]).ToLowerInvariant();
        if (nueva <= s.Version) return;                                       // al día
        if (Detenida() == nueva.ToString()) throw new Parar("la " + nueva + " ya falló en este equipo: no se repite");
        string id = Id(s);
        if (id == "") throw new Parar("no se pudo leer el ID: no se actualiza");
        if (!LeToca(m, id)) return;
        if (!ahora) { int h = DateTime.UtcNow.AddHours(-6).Hour; if (h >= 5 && h < 22) return; }   // hora de Costa Rica
        Libre();

        string msi = Path.Combine(Carpeta, "soporte.msi");
        using (var w = Web()) w.DownloadFile(Instalador, msi);
        try
        {
            using (var f = new FileStream(msi, FileMode.Open, FileAccess.Read, FileShare.Read))   // abierto: nadie lo cambia hasta terminar
            {
                using (var h = SHA256.Create())
                    if (BitConverter.ToString(h.ComputeHash(f)).Replace("-", "").ToLowerInvariant() != huella) throw new Parar("la huella no coincide: no se instala");
                Firma(msi);
                // La firma dice que es nuestro; esto, que es Soporte y no otro instalador nuestro ni uno viejo
                if (!Nombres.Contains(Propiedad(msi, "ProductName"))) throw new Parar("el instalador no es de Soporte");
                if (Corta(new Version(Propiedad(msi, "ProductVersion"))) != Corta(nueva)) throw new Parar("la versión del instalador no es la anunciada");
                string viejo = Path.Combine(Carpeta, "anterior.msi");
                File.Copy(s.Paquete, viejo, true);                            // el instalador que Windows guardó de la versión de ahora
                Libre();
                int c = Msi("/i \"" + msi + "\"");
                string mal = c != 0 && c != 3010 ? "el instalador terminó con " + c : Quedo(nueva, id);
                if (mal == null) { Anotar("actualizado de " + s.Version + " a " + nueva); File.Delete(viejo); return; }
                File.WriteAllText(Path.Combine(Carpeta, "detenida.txt"), nueva.ToString());
                Volver(viejo, s.Version, id, mal);
            }
        }
        finally { try { File.Delete(msi); } catch (IOException) { } }
    }

    static void Volver(string viejo, Version antes, string id, string mal)
    {
        var x = Instalada();
        if (x == null || x.Version != antes)
        {
            if (x != null) Msi("/x " + x.Codigo);
            Msi("/i \"" + viejo + "\"");
        }
        string q = Quedo(antes, id);
        throw new Parar("la nueva falló (" + mal + "); " + (q == null ? "se volvió a la " + antes : "Y NO SE PUDO VOLVER: " + q));
    }

    /** null = quedó bien: versión, servicio andando y mismo ID, tres veces seguidas (30 s) y en 3 minutos como mucho. */
    static string Quedo(Version v, string id)
    {
        string mal = ""; int bien = 0;
        for (int i = 0; i < 18; i++)
        {
            Thread.Sleep(10000);
            int van = bien; bien = 0;                                         // cualquier tropiezo vuelve a empezar la cuenta
            var s = Instalada();
            if (s == null) { mal = "no quedó instalado"; continue; }
            if (Corta(s.Version) != Corta(v)) { mal = "quedó la " + s.Version; continue; }
            try { using (var c = new ServiceController(App)) if (c.Status != ServiceControllerStatus.Running) { mal = "el servicio no arrancó"; continue; } }
            catch (InvalidOperationException) { mal = "no está el servicio"; continue; }
            string ahora = Id(s);
            if (ahora == id) { bien = van + 1; if (bien == 3) return null; mal = "no se sostuvo"; continue; }
            mal = ahora == "" ? "no contesta su ID" : "cambió el ID";
        }
        return mal;
    }

    /** Ni una sesión de soporte abierta ni una impresión en curso. Si no se puede saber, se espera. */
    static void Libre()
    {
        using (var b = new ManagementObjectSearcher("SELECT CommandLine FROM Win32_Process WHERE Name = '" + App + ".exe'"))
            foreach (ManagementObject p in b.Get())
            {
                string l = p["CommandLine"] as string;
                if (l == null) throw new Parar("no se sabe si hay una sesión abierta: se espera");
                if (l.Contains("--cm")) throw new Parar("hay una sesión de soporte abierta: se espera");
            }
        using (var b = new ManagementObjectSearcher("SELECT JobStatus FROM Win32_PrintJob"))
            if (b.Get().Count > 0) throw new Parar("se está imprimiendo: se espera");
    }

    /** Etapas: «equipos» = huellas de los ID elegidos; «porcentaje» = cuántos de cada 100 entran. Lo que falte vale cero. */
    static bool LeToca(Dictionary<string, object> m, string id)
    {
        byte[] h; using (var x = SHA256.Create()) h = x.ComputeHash(Encoding.ASCII.GetBytes("factupos:" + id));
        string t = BitConverter.ToString(h).Replace("-", "").ToLowerInvariant();
        object v;
        if (m.TryGetValue("equipos", out v) && v is System.Collections.IEnumerable && ((System.Collections.IEnumerable)v).Cast<object>().Contains(t)) return true;
        return m.TryGetValue("porcentaje", out v) && v is int && (h[0] * 256 + h[1]) % 100 < (int)v;
    }

    // ── Lo que hay instalado ──
    class Soporte { public Version Version; public string Codigo, Carpeta, Paquete; }

    static RegistryKey Vista(bool nativa)
    {
        return RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, nativa && Environment.Is64BitOperatingSystem ? RegistryView.Registry64 : RegistryView.Registry32);
    }

    static Soporte Instalada()
    {
        using (var k = Vista(true).OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"))
            foreach (var n in k.GetSubKeyNames())
                using (var s = k.OpenSubKey(n))
                {
                    if (s == null || !Nombres.Contains(s.GetValue("DisplayName") as string) || !(s.GetValue("WindowsInstaller") is int)) continue;
                    var r = new Soporte { Codigo = n, Version = Corta(new Version((string)s.GetValue("DisplayVersion"))), Paquete = Producto(n, "LocalPackage") };
                    r.Carpeta = s.GetValue("InstallLocation") as string;
                    if (string.IsNullOrEmpty(r.Carpeta)) r.Carpeta = Path.Combine(Environment.GetEnvironmentVariable("ProgramW6432") ?? Environment.GetEnvironmentVariable("ProgramFiles"), App);
                    if (!File.Exists(r.Paquete)) throw new Parar("Windows no tiene guardado el instalador de ahora: sin cómo volver, no se actualiza");
                    return r;
                }
        return null;
    }

    static Version Corta(Version v) { return new Version(v.Major, v.Minor, Math.Max(v.Build, 0)); }

    static string Id(Soporte s)
    {
        string exe = Path.Combine(s.Carpeta, App + ".exe");
        if (!File.Exists(exe)) return "";
        using (var p = Process.Start(new ProcessStartInfo(exe, "--get-id") { UseShellExecute = false, RedirectStandardOutput = true, CreateNoWindow = true }))
        {
            var t = p.StandardOutput.ReadToEndAsync();
            if (!t.Wait(20000)) { try { p.Kill(); } catch (InvalidOperationException) { } return ""; }
            string id = t.Result.Trim();
            return id.Length >= 6 && id.Length <= 12 && id.All(char.IsDigit) ? id : "";
        }
    }

    static string Detenida() { string f = Path.Combine(Carpeta, "detenida.txt"); return File.Exists(f) ? File.ReadAllText(f).Trim() : ""; }

    // ── Firma y MSI ──
    static void Firma(string f)
    {
        var a = new WTFile { cb = Marshal.SizeOf(typeof(WTFile)), ruta = f };
        IntPtr p = Marshal.AllocHGlobal(a.cb); Marshal.StructureToPtr(a, p, false);
        // sin ventanas · toda la cadena menos la raíz, con revocación · con sello de tiempo sigue valiendo después de vencer
        var d = new WTData { cb = Marshal.SizeOf(typeof(WTData)), ui = 2, revoc = 1, union = 1, archivo = p, estado = 0, flags = 0x80 };
        var g = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE");
        int r = WinVerifyTrust(new IntPtr(-1), ref g, ref d);
        Marshal.DestroyStructure(p, typeof(WTFile)); Marshal.FreeHGlobal(p);
        if (r != 0) throw new Parar("el instalador no lleva una firma válida (0x" + r.ToString("X8") + "): no se instala");
        string n = new X509Certificate2(X509Certificate.CreateFromSignedFile(f)).GetNameInfo(X509NameType.SimpleName, false);
        if (n != Firmante) throw new Parar("el instalador lo firmó otro («" + n + "»): no se instala");
    }

    static string Propiedad(string msi, string cual)
    {
        IntPtr b, v, r;
        if (MsiOpenDatabase(msi, IntPtr.Zero, out b) != 0) throw new Parar("no se pudo abrir el instalador");
        try
        {
            if (MsiDatabaseOpenView(b, "SELECT `Value` FROM `Property` WHERE `Property` = '" + cual + "'", out v) != 0) return "";
            try
            {
                if (MsiViewExecute(v, IntPtr.Zero) != 0 || MsiViewFetch(v, out r) != 0) return "";
                try { int n = 512; var t = new StringBuilder(n); return MsiRecordGetString(r, 1, t, ref n) == 0 ? t.ToString() : ""; }
                finally { MsiCloseHandle(r); }
            }
            finally { MsiCloseHandle(v); }
        }
        finally { MsiCloseHandle(b); }
    }

    static string Producto(string codigo, string cual)
    {
        int n = 1024; var t = new StringBuilder(n);
        return MsiGetProductInfo(codigo, cual, t, ref n) == 0 ? t.ToString() : "";
    }

    static int Msi(string que) { return Correr(Sistema("msiexec.exe"), que + " /qn /norestart", 900); }

    // ── Lo chico ──
    static string Sistema(string f) { return Path.Combine(Environment.SystemDirectory, f); }

    static WebClient Web() { var w = new WebClient { Encoding = Encoding.UTF8 }; w.Headers["User-Agent"] = "FactuPOS-Actualizacion/" + Assembly.GetExecutingAssembly().GetName().Version.ToString(3); return w; }

    static int Correr(string exe, string con, int segundos)
    {
        using (var p = Process.Start(new ProcessStartInfo(exe, con) { UseShellExecute = false, CreateNoWindow = true }))
        {
            if (p.WaitForExit(segundos * 1000)) return p.ExitCode;
            throw new Parar(Path.GetFileName(exe) + " no terminó en " + segundos + " s");
        }
    }

    static void Anotar(string t)
    {
        try
        {
            string f = Path.Combine(Carpeta, "registro.txt");
            if (File.Exists(f) && new FileInfo(f).Length > 200000) File.Delete(f);
            File.AppendAllText(f, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + t + Environment.NewLine);
        }
        catch (Exception) { }
        Console.WriteLine(t);
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct WTFile { public int cb; public string ruta; public IntPtr h, sujeto; }
    [StructLayout(LayoutKind.Sequential)]
    struct WTData { public int cb; public IntPtr a, b; public int ui, revoc, union; public IntPtr archivo; public int estado; public IntPtr h, url; public int flags, contexto; public IntPtr sig; }
    [DllImport("wintrust.dll")] static extern int WinVerifyTrust(IntPtr w, ref Guid g, ref WTData d);
    [DllImport("msi.dll", CharSet = CharSet.Unicode)] static extern int MsiOpenDatabase(string f, IntPtr modo, out IntPtr h);
    [DllImport("msi.dll", CharSet = CharSet.Unicode)] static extern int MsiDatabaseOpenView(IntPtr b, string q, out IntPtr v);
    [DllImport("msi.dll")] static extern int MsiViewExecute(IntPtr v, IntPtr r);
    [DllImport("msi.dll")] static extern int MsiViewFetch(IntPtr v, out IntPtr r);
    [DllImport("msi.dll", CharSet = CharSet.Unicode)] static extern int MsiRecordGetString(IntPtr r, int c, StringBuilder t, ref int n);
    [DllImport("msi.dll", CharSet = CharSet.Unicode)] static extern int MsiGetProductInfo(string p, string que, StringBuilder t, ref int n);
    [DllImport("msi.dll")] static extern int MsiCloseHandle(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool MoveFileEx(string a, string b, int f);
}
