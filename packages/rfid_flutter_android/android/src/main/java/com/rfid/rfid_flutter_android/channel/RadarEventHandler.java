package com.rfid.rfid_flutter_android.channel;

import android.os.Handler;
import android.os.Looper;

import java.util.Map;

import io.flutter.plugin.common.EventChannel;

public class RadarEventHandler implements EventChannel.StreamHandler {
    private static EventChannel.EventSink sink;
    private static final Handler handler = new Handler(Looper.getMainLooper());

    public static void emit(Map<String, Object> event) {
        handler.post(() -> {
            EventChannel.EventSink current = sink;
            if (current == null) return;
            try {
                current.success(event);
            } catch (Throwable ignored) {
                // The screen may have closed while a radar frame was still queued.
            }
        });
    }

    @Override
    public void onListen(Object arguments, EventChannel.EventSink events) {
        sink = events;
    }

    @Override
    public void onCancel(Object arguments) {
        sink = null;
    }
}
