package quest.dexedrne.sevenduo;

import android.os.Bundle;
import android.os.SystemClock;
import android.util.Log;
import java.io.IOException;
import org.json.*;
import static quest.dexedrne.sevenduo.Chat.*;

// Separate, network-disabled APK. Exercise real Android JSON, Keystore and Activity recreation.
public final class Offline extends Terminal {
    static volatile int step, polls, posts, reads, logouts;
    static long started;

    static void check(boolean ok, String what) {
        if (!ok) throw new AssertionError(what);
    }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        if (step == 0) started = SystemClock.elapsedRealtime();
        main.post(this::advance);
    }

    @Override void openBrowser() {} // Browser stays beside the activity without triggering onResume.

    @Override JSONObject call(String url, JSONObject body, String auth) throws Exception {
        if (url.endsWith("/cli/start")) return new JSONObject().put("code","DEMO").put("secret","fixture");
        if (url.endsWith("/cli/poll")) {
            check("DEMO".equals(body.getString("code")), "approval code");
            if (++polls == 1) throw new IOException();
            return new JSONObject().put("status","ok").put("handle","alice").put("cliToken","local");
        }
        if (url.endsWith("/cli/token")) {
            check("local".equals(auth) && body.getBoolean("silent"), "preserve silent sign-in");
            return new JSONObject().put("token","bearer").put("cliToken",JSONObject.NULL);
        }
        if (url.endsWith("/cli/logout")) { logouts++; return new JSONObject(); }
        if (url.endsWith("/api/where")) {
            return new JSONObject("{\"where\":{\"bob\":[{\"tag\":\"Layer\",\"name\":\"Layer 777\",\"colour\":\"#1f7fdc\",\"url\":\"https://remilia.sevensevenseven.net/\",\"join\":\"?room=4NHVM\",\"doing\":\"Wave 7\",\"party\":[2,4]}]}}");
        }
        check("bearer".equals(auth), "access token");
        if (body != null) {
            check("9".equals(body.getString("reply_to_id")) && "hello".equals(body.getString("text")), "reply");
            posts++;
            return new JSONObject();
        }
        if (step == 5) throw new Expired();
        if (++reads == 2) Thread.sleep(900);
        return new JSONObject("{\"messages\":[{\"id\":10,\"author\":{\"handle\":\"alice\"},\"reply_to_id\":9,\"text\":\"gm\"},"
            + "{\"id\":9,\"author\":{\"handle\":null,\"username\":\"bob\"},\"text\":null,\"media\":[{\"url\":\"/file\"}]}]}");
    }

    void advance() {
        check(SystemClock.elapsedRealtime()-started < 60000, "test timeout at step "+step);
        switch (step) {
        case 0:
            check(token == null && login == null, "start with clean test data");
            start();
            step++;
            break;
        case 1:
            if (polls == 1 && !busy) {
                check(login != null, "keep approval after transient error");
                step++;
                recreate();
                return;
            }
            break;
        case 2:
            if (messages.size() != 2 || busy) break;
            check(token.equals("local") && "bob".equals(author(messages.get(0))), "null token and author fallback");
            check(text(messages.get(0),"text","").isEmpty() && lines.getChildCount() == 3, "media row");
            check(media(new JSONObject()) == null, "empty link");
            try {
                check(joinURL(new JSONObject("{\"url\":\"https://game.test/\",\"join\":\"?room=4NHVM\",\"party\":[1,2]}")) != null, "valid same-origin joinURL");
                check(joinURL(new JSONObject("{\"url\":\"https://game.test/\",\"join\":\"?room=FULL1\",\"party\":[2,2]}")) == null, "full party hides joinURL");
                check(joinURL(new JSONObject("{\"url\":\"https://game.test/\",\"join\":\"https://evil.test/?room=x\"}")) == null, "cross-origin joinURL rejected");
                check(joinURL(new JSONObject("{\"url\":\"https://game.test/\",\"join\":\"//evil.test/x\"}")) == null, "protocol-relative joinURL rejected");
                check("Wave 7 (2/4) 5m".equals(richMeta(new JSONObject("{\"doing\":\"Wave 7\",\"party\":[2,4],\"since\":1000}"), 301_000L)), "richMeta formats doing, party, and since");
            } catch (JSONException e) { throw new AssertionError(e); }
            input.setText("/r");
            submit();
            check(reply == messages.get(0), "skip self");
            update();
            input.setText("/find bob");
            submit();
            check("bob".equals(find), "local command during refresh");
            input.setText("hello");
            submit();
            submit();
            input.append(" next");
            step++;
            break;
        case 3:
            if (busy || posts == 0) break;
            check(posts == 1 && reply == null && " next".equals(input.getText().toString()), "send exactly once, preserve edits");
            select(messages.get(0));
            input.setText("saved draft");
            step++;
            recreate();
            return;
        case 4:
            if (busy || messages.isEmpty()) break;
            check("saved draft".equals(input.getText().toString()) && "bob".equals(author(reply)), "restore reply and draft");
            step++;
            update();
            break;
        case 5:
            if (busy || handle != null) break;
            check(logouts == 0 && stored == null, "expiry clears local session without logout");
            step++;
            start();
            break;
        case 6:
            if (busy || handle == null) break;
            check("saved draft".equals(input.getText().toString()) && "bob".equals(author(reply)), "same user after expiry");
            leave();
            step++;
            break;
        case 7:
            if (logouts == 0) break;
            check(token == null && stored == null, "logout");
            preview();
            input.setText("/r ~canal");
            submit();
            check(reply == messages.get(3), "latest named reply");
            input.setText("//test");
            submit();
            check(posts == 1 && status.getText().toString().contains("Preview only"), "preview stays offline");
            Log.i("SevenChecks", "PASS sign-in retry, recreation, silent token, media, queued reply, expiry, logout and preview");
            return;
        }
        main.postDelayed(this::advance, 80);
    }
}
