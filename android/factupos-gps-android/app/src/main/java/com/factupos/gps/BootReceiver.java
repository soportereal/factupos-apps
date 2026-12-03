package com.factupos.gps;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Al encender el teléfono (o al actualizar la app) vuelve a arrancar el registro si el agente lo había dejado ACTIVO. */
public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        if (!Config.activo(c) || Config.token(c).isEmpty()) return;
        try {
            RastreoService.arrancar(c);
        } catch (Exception e) {
            // Android 14+ puede no dejar arrancarlo desde aquí: queda pendiente hasta que el agente abra la app
            Config.error(c, "Abra FactuPOS GPS para reanudar el registro");
        }
    }
}
