package com.uni.c2;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.util.Log;

public class C2Receiver extends BroadcastReceiver {
    private static final String TAG = "C2Receiver";

    @Override
    public void onReceive(Context context, Intent intent) {
        Log.i(TAG, "Boot completed, restarting C2 service");

        Intent serviceIntent = new Intent(context, C2Service.class);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(serviceIntent);
        } else {
            context.startService(serviceIntent);
        }
    }
}