// FactuPOS Wi-Fi (#4129): lo que la app le pide al proceso que corre como «shell» gracias a Shizuku.
package com.factupos.wifi;

interface IServicioShell {
    // Shizuku lo llama al cerrar el servicio (número reservado por Shizuku).
    void destroy() = 16777114;

    // Pone el nombre y la clave en la Zona Wi-Fi y la enciende. Devuelve "OK" o el motivo del fallo.
    String encender(String nombre, String clave) = 1;

    // Apaga la Zona Wi-Fi. Devuelve "OK" o el motivo del fallo.
    String apagar() = 2;

    // Corre un comando como shell y devuelve lo que imprimió.
    String ejecutar(String comando) = 3;

    // Datos para el botón Diagnóstico.
    String diagnostico() = 4;

    // 1.0.2: el estado leído del sistema (el Honor no manda el aviso «pegajoso»): JSON con
    // ap (13 = encendida), ifaces, rx/tx (bytes de la Zona Wi-Fi) y clientes [{mac, ip}].
    String estado() = 5;

    // 1.1.4: el PROXY corre acá, como «shell» (uid 2000): el Honor no dejaba que el iPhone le llegara a la app.
    // Lo arranca si no está; devuelve JSON con los totales y, con recoger, los bytes por IP desde la última vez.
    String proxy(boolean recoger) = 6;
}
