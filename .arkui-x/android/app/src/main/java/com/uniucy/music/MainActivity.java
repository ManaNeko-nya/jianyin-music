package com.uniucy.music;

import android.Manifest;
import android.content.ClipData;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Base64;
import android.util.DisplayMetrics;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowMetrics;

import java.io.ByteArrayOutputStream;
import java.io.FileOutputStream;
import java.io.File;
import java.io.FileWriter;
import java.io.InputStream;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

import ohos.stage.ability.adapter.StageActivity;

public class MainActivity extends StageActivity {
    public static MainActivity current;

    private static final int REQ_PICK_IMAGE = 21;
    private static final int REQ_PICK_AUDIO = 22;
    /** 头像超过这个边长就等比缩小，避免把原图整张塞过桥。 */
    private static final int AVATAR_MAX_SIDE = 1024;

    private ImagePickCallback pickCallback;
    private AudioPickCallback audioPickCallback;
    private String audioDestDir = "";

    /** 选图结果回调：空 base64 表示用户取消。 */
    public interface ImagePickCallback {
        void onResult(String base64, String name, String mime);
    }

    /** 选音频结果回调：返回已复制到应用目录的文件 JSON 数组，空数组表示取消。 */
    public interface AudioPickCallback {
        void onResult(String json);
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        current = this;
        writeInsets();
        setInstanceName("com.uniucy.music:entry:EntryAbility:");
        super.onCreate(savedInstanceState);
        new AppBridgePlugin(this, "AppBridge", getInstanceId());
        requestNotificationPermission();
    }

    public void applySystemBars(boolean lightContent) {
        runOnUiThread(() -> {
            Window window = getWindow();
            View decor = window.getDecorView();
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowInsetsController controller = decor.getWindowInsetsController();
                if (controller != null) {
                    int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    controller.setSystemBarsAppearance(lightContent ? 0 : mask, mask);
                }
            } else {
                int flags = decor.getSystemUiVisibility();
                int light = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
                    | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                decor.setSystemUiVisibility(lightContent ? (flags & ~light) : (flags | light));
            }
            window.setStatusBarColor(Color.TRANSPARENT);
            window.setNavigationBarColor(Color.TRANSPARENT);
        });
    }

    private void requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33
            && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[] { Manifest.permission.POST_NOTIFICATIONS }, 11);
        }
    }

    /** 打开系统文件选择器选一张图片；结果在主线程回调。 */
    public void pickImage(ImagePickCallback callback) {
        this.pickCallback = callback;
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("image/*");
        try {
            startActivityForResult(intent, REQ_PICK_IMAGE);
        } catch (Throwable t) {
            finishPick("", "", "");
        }
    }

    /** 打开系统文件选择器多选音频；复制到 destDir 后回调本地路径 JSON。 */
    public void pickAudio(AudioPickCallback callback, String destDir) {
        this.audioPickCallback = callback;
        this.audioDestDir = destDir;
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("audio/*");
        intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        try {
            startActivityForResult(intent, REQ_PICK_AUDIO);
        } catch (Throwable t) {
            finishAudioPick("[]");
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQ_PICK_AUDIO) {
            List<Uri> uris = new ArrayList<>();
            if (resultCode == android.app.Activity.RESULT_OK && data != null) {
                ClipData clip = data.getClipData();
                if (clip != null) {
                    for (int i = 0; i < clip.getItemCount(); i++) {
                        Uri uri = clip.getItemAt(i).getUri();
                        if (uri != null) {
                            uris.add(uri);
                        }
                    }
                } else if (data.getData() != null) {
                    uris.add(data.getData());
                }
            }
            String destDir = audioDestDir;
            new Thread(() -> copyAudioFiles(uris, destDir)).start();
            return;
        }
        if (requestCode != REQ_PICK_IMAGE) {
            return;
        }
        Uri uri = resultCode == android.app.Activity.RESULT_OK && data != null ? data.getData() : null;
        if (uri == null) {
            finishPick("", "", "");
            return;
        }
        new Thread(() -> encodePickedImage(uri)).start();
    }

    /** 读图、等比缩小到 AVATAR_MAX_SIDE 内、压成 JPEG 再转 base64，避免大图塞爆平台桥。 */
    private void encodePickedImage(Uri uri) {
        String base64 = "";
        String name = "avatar.jpg";
        String mime = "image/jpeg";
        try (InputStream input = getContentResolver().openInputStream(uri)) {
            Bitmap source = BitmapFactory.decodeStream(input);
            if (source != null) {
                Bitmap scaled = scaleDown(source);
                ByteArrayOutputStream output = new ByteArrayOutputStream();
                scaled.compress(Bitmap.CompressFormat.JPEG, 88, output);
                base64 = Base64.encodeToString(output.toByteArray(), Base64.NO_WRAP);
                if (scaled != source) {
                    scaled.recycle();
                }
                source.recycle();
            }
        } catch (Throwable ignored) {
        }
        String finalBase64 = base64;
        String finalName = name;
        String finalMime = mime;
        runOnUiThread(() -> finishPick(finalBase64, finalName, finalMime));
    }

    private Bitmap scaleDown(Bitmap source) {
        int longest = Math.max(source.getWidth(), source.getHeight());
        if (longest <= AVATAR_MAX_SIDE) {
            return source;
        }
        float ratio = (float) AVATAR_MAX_SIDE / longest;
        int width = Math.max(1, Math.round(source.getWidth() * ratio));
        int height = Math.max(1, Math.round(source.getHeight() * ratio));
        return Bitmap.createScaledBitmap(source, width, height, true);
    }

    private void finishPick(String base64, String name, String mime) {
        ImagePickCallback callback = pickCallback;
        pickCallback = null;
        if (callback != null) {
            callback.onResult(base64, name, mime);
        }
    }

    private String audioDisplayName(Uri uri) {
        try (android.database.Cursor cursor = getContentResolver().query(uri,
            new String[] { android.provider.OpenableColumns.DISPLAY_NAME }, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                int index = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME);
                if (index >= 0) {
                    String name = cursor.getString(index);
                    if (name != null && !name.isEmpty()) {
                        return name;
                    }
                }
            }
        } catch (Throwable ignored) {
        }
        String fallback = uri.getLastPathSegment();
        return fallback != null && !fallback.isEmpty() ? fallback : "audio.mp3";
    }

    /** 把选中的音频复制到应用目录，避免临时 URI 授权过期后无法播放。 */
    private void copyAudioFiles(List<Uri> uris, String destDir) {
        JSONArray result = new JSONArray();
        try {
            File dir = new File(destDir);
            if (!dir.exists()) {
                dir.mkdirs();
            }
            int index = 0;
            for (Uri uri : uris) {
                String name = audioDisplayName(uri);
                String ext = "";
                int dot = name.lastIndexOf('.');
                if (dot > 0) {
                    ext = name.substring(dot);
                }
                File target = new File(dir, "a_" + System.currentTimeMillis() + "_" + index + ext);
                try (InputStream input = getContentResolver().openInputStream(uri);
                     FileOutputStream output = new FileOutputStream(target)) {
                    if (input == null) {
                        continue;
                    }
                    byte[] buffer = new byte[8192];
                    int read;
                    while ((read = input.read(buffer)) > 0) {
                        output.write(buffer, 0, read);
                    }
                } catch (Throwable ignored) {
                    target.delete();
                    continue;
                }
                JSONObject item = new JSONObject();
                item.put("path", target.getAbsolutePath());
                item.put("name", name);
                result.put(item);
                index++;
            }
        } catch (Throwable ignored) {
        }
        String json = result.toString();
        runOnUiThread(() -> finishAudioPick(json));
    }

    private void finishAudioPick(String json) {
        AudioPickCallback callback = audioPickCallback;
        audioPickCallback = null;
        if (callback != null) {
            callback.onResult(json);
        }
    }

    /** ArkUI-X 的 window.getWindowAvoidArea 在 Android 返回 0，这里把真实安全区交给 ArkTS。 */
    private void writeInsets() {
        try {
            int top;
            int bottom;
            int left;
            int right;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowMetrics metrics = getWindowManager().getCurrentWindowMetrics();
                WindowInsets insets = metrics.getWindowInsets();
                Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                top = bars.top;
                bottom = bars.bottom;
                left = bars.left;
                right = bars.right;
            } else {
                top = dimen("status_bar_height");
                bottom = dimen("navigation_bar_height");
                left = 0;
                right = 0;
            }
            DisplayMetrics dm = getResources().getDisplayMetrics();
            File dir = new File(getFilesDir(), "files");
            dir.mkdirs();
            try (FileWriter writer = new FileWriter(new File(dir, "insets.txt"))) {
                writer.write("top=" + top + ";bottom=" + bottom + ";left=" + left + ";right=" + right
                    + ";density=" + dm.density + ";");
            }
        } catch (Throwable ignored) {
        }
    }

    private int dimen(String name) {
        int id = getResources().getIdentifier(name, "dimen", "android");
        return id > 0 ? getResources().getDimensionPixelSize(id) : 0;
    }
}
