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
}
