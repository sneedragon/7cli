package quest.dexedrne.sevenduo;

import android.app.*;
import android.content.Intent;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.*;
import android.security.keystore.*;
import android.text.*;
import android.text.style.ForegroundColorSpan;
import android.util.Base64;
import android.view.*;
import android.view.inputmethod.EditorInfo;
import android.widget.*;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.*;
import java.util.concurrent.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import javax.net.ssl.HttpsURLConnection;
import org.json.*;
import static quest.dexedrne.sevenduo.Chat.*;

public class Terminal extends Activity {
    static final String HUB = "https://sevensevenseven.net";
    static final String CHAT = "https://www.remilia.net/api/v1/global-chat/messages";
    static final int BG = 0xff141620, BAR = 0xff1f2231, GREEN = 0xff64df83,
        WHITE = 0xffeff1f7, DIM = 0xff9da6bf, PINK = 0xffffa6b7, CYAN = 0xff65dbd6;
    final Handler main = new Handler(Looper.getMainLooper());
    final ExecutorService worker = Executors.newSingleThreadExecutor();
    final Runnable tick = this::update;
    LinearLayout root, lines;
    ScrollView history;
    TextView status, target, search, approval, cancel;
    Bundle draft;
    String stored, rendered;
    boolean refreshing, follow = true;
    Runnable afterPoll;
    EditText input;
    String handle, token, access;
    long until, deadline;
    JSONObject login, reply;
    boolean preview, active, busy;
    List<JSONObject> messages = new ArrayList<>();
    Map<String, List<JSONObject>> tags = new HashMap<>();
    long nextTagsAt;
    String find = "";

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(BG);
        setContentView(root);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((v, insets) -> {
                android.graphics.Insets area = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(area.left, area.top, area.right, area.bottom);
                return insets;
            });
        }
        home();
        try {
            draft = saved == null ? null : saved.getBundle("composer");
            stored = getPreferences(0).getString("saved", null);
            if (stored != null) {
                byte[] bytes = Base64.decode(stored, Base64.NO_WRAP);
                Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
                c.init(Cipher.DECRYPT_MODE, key(), new GCMParameterSpec(128, bytes, 0, 12));
                JSONObject account = new JSONObject(new String(c.doFinal(bytes, 12, bytes.length-12), StandardCharsets.UTF_8));
                if (account.has("ticket")) {
                    login = account.getJSONObject("ticket");
                    deadline = account.getLong("deadline");
                    showCode();
                } else {
                    token = required(account, "token");
                    handle = required(account, "handle");
                    chat();
                }
            } else if (draft != null && draft.getBoolean("preview")) preview();
        } catch (Exception e) { notice("Couldn’t open saved session. Sign in again."); }
    }

    Bundle captureDraft() {
        Bundle state = new Bundle();
        state.putString("owner", handle);
        state.putBoolean("preview", preview);
        state.putString("draft", input.getText().toString());
        state.putString("find", find);
        if (reply != null) {
            state.putString("id", text(reply, "id", ""));
            state.putString("author", author(reply));
        }
        return state;
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        super.onSaveInstanceState(out);
        if (input != null && handle != null) out.putBundle("composer", captureDraft());
        else if (draft != null) out.putBundle("composer", draft);
    }

    SecretKey key() throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        if (store.containsAlias("cli")) return (SecretKey)store.getKey("cli", null);
        KeyGenerator gen = KeyGenerator.getInstance("AES", "AndroidKeyStore");
        gen.init(new KeyGenParameterSpec.Builder("cli", KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build());
        return gen.generateKey();
    }

    void save(String next, String name) throws Exception {
        if (next.isEmpty() || name.isEmpty()) throw new IOException();
        persist(new JSONObject().put("token", next).put("handle", name));
        token = next;
        handle = name;
    }

    void persist(JSONObject account) throws Exception {
        Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE, key());
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        bytes.write(c.getIV());
        bytes.write(c.doFinal(account.toString().getBytes(StandardCharsets.UTF_8)));
        String encoded = Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP);
        if (!replaceStored(encoded)) throw new IOException();
    }

    boolean replaceStored(String next) {
        synchronized (Terminal.class) {
            if (Thread.currentThread().isInterrupted() || !Objects.equals(stored, getPreferences(0).getString("saved", null))) return false;
            if (!getPreferences(0).edit().putString("saved", next).commit()) return false;
            stored = next;
            return true;
        }
    }

    @Override protected void onResume() { super.onResume(); active = true; schedule(0); }
    @Override protected void onPause() { active = false; main.removeCallbacks(tick); super.onPause(); }
    @Override protected void onDestroy() { worker.shutdownNow(); main.removeCallbacksAndMessages(null); super.onDestroy(); }

    void schedule(int delay) {
        main.removeCallbacks(tick);
        if (active && !preview && (token != null || login != null)) main.postDelayed(tick, delay);
    }

    int dp(int p) { return Math.round(p * getResources().getDisplayMetrics().density); }
    TextView label(String value, int color) {
        TextView v = new TextView(this);
        v.setTypeface(Typeface.MONOSPACE);
        v.setTextSize(15);
        v.setText(value);
        v.setTextColor(color);
        v.setPadding(dp(14), dp(9), dp(14), dp(9));
        return v;
    }

    TextView action(String value, Runnable onTap) {
        TextView v = label(value, GREEN);
        v.setBackgroundColor(BAR);
        v.setGravity(Gravity.CENTER);
        v.setMinHeight(dp(48));
        v.setOnClickListener(x -> onTap.run());
        return v;
    }

    void home() {
        root.removeAllViews();
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        LinearLayout content = new LinearLayout(this);
        content.setGravity(Gravity.CENTER_VERTICAL);
        content.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(20);
        content.setPadding(pad, pad, pad, pad);
        scroll.addView(content);
        root.addView(scroll, new LinearLayout.LayoutParams(-1, -1));
        content.addView(label("~guest> 7cli", GREEN));
        TextView banner = label("7CLI ✿", WHITE);
        banner.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        banner.setTextSize(48);
        content.addView(banner);
        content.addView(label("[global]  remilia.net\n[auth]    777.network\n[tag]     off", CYAN));
        status = label("", PINK);
        content.addView(status);
        TextView start = action("Sign in with 777  ↗", this::start);
        start.setBackgroundColor(GREEN);
        start.setTextColor(BG);
        content.addView(start);
        approval = action("", this::openBrowser);
        approval.setVisibility(View.GONE);
        content.addView(approval);
        cancel = action("Cancel approval", () -> { if (!busy) reset(false); });
        cancel.setVisibility(View.GONE);
        content.addView(cancel);
        content.addView(action("[ Try offline preview ]", this::preview));
        content.addView(label("\nOriginal 7CLI by Sneed (~777)\nUnofficial mobile port · MIT", DIM));
    }

    void showCode() {
        approval.setText("Approve " + text(login, "code", "") + " ↗");
        approval.setVisibility(View.VISIBLE);
        cancel.setVisibility(View.VISIBLE);
        schedule(2000);
    }

    void openBrowser() {
        if (login == null) return;
        open(Uri.parse(HUB + "/cli/auth?code=" + Uri.encode(text(login, "code", ""))));
    }

    void open(Uri uri) {
        try { startActivity(new Intent(Intent.ACTION_VIEW, uri)); }
        catch (Exception e) { notice("No browser available. Tap the link to retry."); }
    }

    void preview() {
        if (busy) return;
        if (login != null) { notice("Cancel the pending approval first."); return; }
        preview = true;
        handle = "guest";
        String[] users = {"ribbon", "canal", "iris", "canal", "guest", "ribbon"};
        String[] sample = {"gm everybody","anyone playing saloon?","i have 3 chips left","plenty","on the train rn","deal me in"};
        for (int i=0; i<users.length; i++) {
            try { messages.add(new JSONObject().put("id", i+1).put("text", sample[i])
                .put("author",new JSONObject().put("handle", users[i]))); }
            catch (JSONException impossible) { throw new AssertionError(impossible); }
        }
        chat();
    }

    void chat() {
        root.removeAllViews();
        TextView top = action("7CLI /global  " + (preview ? "[preview]" : "[mobile]") + "   /help", this::help);
        top.setTextColor(WHITE);
        root.addView(top);
        follow = true;
        history = new ScrollView(this);
        history.setOnScrollChangeListener((v,x,y,oldX,oldY) -> follow = !v.canScrollVertically(1));
        history.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob) -> {
            if (follow && b-t != ob-ot) scrollDown();
        });
        lines = new LinearLayout(this);
        lines.setOrientation(LinearLayout.VERTICAL);
        lines.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob) -> {
            if (follow && b-t != ob-ot) scrollDown();
        });
        history.addView(lines);
        root.addView(history, new LinearLayout.LayoutParams(-1, 0, 1));
        status = label("", PINK);
        status.setVisibility(View.GONE);
        status.setOnClickListener(v -> notice(""));
        root.addView(status);
        search = action("", () -> { find = ""; render(); });
        root.addView(search);
        target = action("", () -> { reply = null; target.setVisibility(View.GONE); });
        target.setVisibility(View.GONE);
        root.addView(target);
        LinearLayout row = new LinearLayout(this);
        row.setBackgroundColor(BAR);
        TextView prompt = action("~" + handle + ">", this::help);
        prompt.setSingleLine(true);
        prompt.setMaxEms(8);
        prompt.setEllipsize(TextUtils.TruncateAt.MIDDLE);
        row.addView(prompt);
        input = new EditText(this);
        input.setSingleLine(true);
        input.setImeOptions(EditorInfo.IME_ACTION_SEND | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
        input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        input.setTypeface(Typeface.MONOSPACE);
        input.setTextColor(WHITE);
        input.setTextSize(15);
        input.setHint("chat or /help");
        input.setHintTextColor(DIM);
        input.setOnEditorActionListener((v, id, e) -> {
            if (e == null || e.getAction() == KeyEvent.ACTION_DOWN) submit();
            return true;
        });
        row.addView(input, new LinearLayout.LayoutParams(0, -2, 1));
        TextView send = action("↵", this::submit);
        send.setContentDescription("Send");
        send.setTextColor(BG);
        send.setBackgroundColor(GREEN);
        row.addView(send);
        root.addView(row);
        if (draft != null && handle.equals(draft.getString("owner")) && preview == draft.getBoolean("preview")) {
            input.setText(draft.getString("draft", ""));
            input.setSelection(input.length());
            find = draft.getString("find", "");
            if (draft.containsKey("id")) {
                try { select(new JSONObject().put("id",draft.getString("id"))
                    .put("author",new JSONObject().put("handle",draft.getString("author")))); }
                catch (JSONException impossible) { throw new AssertionError(impossible); }
            }
        }
        draft = null;
        render();
    }

    void select(JSONObject message) {
        reply = message;
        target.setText("↩ ~" + author(message) + "   ×");
        target.setVisibility(View.VISIBLE);
    }

    void scrollDown() {
        ScrollView view = history;
        view.post(() -> { if (follow) view.scrollTo(0, lines.getHeight()); });
    }

    static final String[][] GAMES = {
        {"Layer 777", "https://remilia.sevensevenseven.net/"},
        {"SPIDERTAG", "https://spidertag.vyvanse.beer/"},
        {"SALOON", "https://saloon.cards/"},
        {"RadZombies", "https://radzombies.vyvanse.beer/"},
        {"RadPayne", "https://radpayne.vyvanse.beer/"},
        {"RADTAP", "https://radtap.vyvanse.beer/"},
        {"SHITBOX", "https://shitbox.vyvanse.beer/"},
    };

    void render() {
        lines.removeAllViews();
        search.setVisibility(find.isEmpty() ? View.GONE : View.VISIBLE);
        search.setText("/find " + find + "  ×");
        Map<String,String> authors = new HashMap<>();
        for (JSONObject m: messages) authors.put(text(m,"id",""),author(m));
        for (JSONObject m: messages) {
            String name = author(m);
            String keyName = name.toLowerCase(Locale.ROOT);
            List<JSONObject> userTags = tags.get(keyName);
            JSONObject firstTag = null;
            String tagText = "";
            if (userTags != null) {
                for (JSONObject g : userTags) {
                    String tg = cleanText(text(g, "tag", ""));
                    if (!tg.isEmpty()) { firstTag = g; tagText = "[" + tg + "] "; break; }
                }
            }
            String prefix = tagText + "~" + name + ": ";
            String body = text(m, "text", "");
            if (body.isEmpty()) body = "[attachment]";
            String parent = text(m,"reply_to_id","");
            if (!parent.isEmpty()) body += "\n↩ " + (authors.containsKey(parent) ? "~"+authors.get(parent) : "#"+parent);
            if (!(prefix+body).toLowerCase(Locale.ROOT).contains(find)) continue;
            SpannableString line = new SpannableString(prefix + body);
            int tint = name.equals(handle) ? GREEN : new int[]{PINK,CYAN,0xffffc960,0xffd999ff}[name.hashCode() & 3];
            if (!tagText.isEmpty()) {
                int tagColor = parseHexColor(text(firstTag, "colour", ""), CYAN);
                line.setSpan(new ForegroundColorSpan(tagColor), 0, tagText.length(), 0);
            }
            line.setSpan(new ForegroundColorSpan(tint), tagText.length(), prefix.length(), 0);
            TextView v = label("", WHITE);
            v.setText(line);
            v.setOnClickListener(x -> select(m));
            lines.addView(v);
            JSONArray files = m.optJSONArray("media");
            for (int i=0; files != null && i<files.length(); i++) {
                URI link = media(files.optJSONObject(i));
                if (link != null) lines.addView(action("[file] " + link.getHost() + " ↗", () -> open(Uri.parse(link.toASCIIString()))));
            }
        }
        if (!find.isEmpty() && lines.getChildCount() == 0) lines.addView(label("No matches", DIM));
        if (follow) scrollDown();
    }

    void notice(String message) {
        status.setVisibility(message.isEmpty() ? View.GONE : View.VISIBLE);
        status.setText(message);
    }

    void help() {
        new AlertDialog.Builder(this).setTitle("7CLI · Sneed (~777)")
            .setMessage("Tap a line or type /r [~user] message to reply.\n//text · send a literal slash\n/find words · filter chat\n/find · clear filter\n/who · recent speakers, tags and Join links\n/play · open 777.network games\n/logout · leave this session")
            .setPositiveButton("Close", null).setNegativeButton(preview ? "Exit preview" : "Sign out", (d,i) -> leave()).show();
    }

    void showWho() {
        TreeSet<String> speakers = new TreeSet<>();
        for (JSONObject m : messages) speakers.add(author(m).toLowerCase(Locale.ROOT));
        ScrollView scroll = new ScrollView(this);
        LinearLayout list = new LinearLayout(this);
        list.setOrientation(LinearLayout.VERTICAL);
        list.setBackgroundColor(BG);
        list.setPadding(dp(8), dp(8), dp(8), dp(8));
        long nowMs = System.currentTimeMillis();
        if (speakers.isEmpty()) {
            list.addView(label("No recent speakers.", DIM));
        } else {
            for (String h : speakers) {
                List<JSONObject> userTags = tags.get(h);
                if (userTags == null || userTags.isEmpty()) {
                    list.addView(label("~" + h, WHITE));
                    continue;
                }
                for (JSONObject g : userTags) {
                    String tg = cleanText(text(g, "tag", ""));
                    String meta = richMeta(g, nowMs);
                    StringBuilder rowText = new StringBuilder();
                    rowText.append("~").append(h);
                    if (!tg.isEmpty()) rowText.append(" [").append(tg).append("]");
                    if (!meta.isEmpty()) rowText.append(" · ").append(meta);
                    TextView tv = label(rowText.toString(), WHITE);
                    if (!tg.isEmpty()) {
                        int tagStart = h.length() + 2;
                        int tagEnd = tagStart + tg.length() + 2;
                        SpannableString sp = new SpannableString(rowText.toString());
                        sp.setSpan(new ForegroundColorSpan(parseHexColor(text(g, "colour", ""), CYAN)), tagStart, tagEnd, 0);
                        tv.setText(sp);
                    }
                    list.addView(tv);
                    URI join = joinURL(g);
                    if (join != null) {
                        String gName = cleanText(text(g, "name", tg.isEmpty() ? "game" : tg));
                        list.addView(action("Join " + gName + " ↗", () -> open(Uri.parse(join.toASCIIString()))));
                    }
                }
            }
        }
        scroll.addView(list);
        new AlertDialog.Builder(this).setTitle("Recent speakers").setView(scroll)
            .setPositiveButton("Close", null).show();
    }

    void showPlay() {
        String[] names = new String[GAMES.length];
        for (int i = 0; i < GAMES.length; i++) names[i] = GAMES[i][0];
        new AlertDialog.Builder(this).setTitle("Play on 777.network")
            .setItems(names, (d, i) -> open(Uri.parse(GAMES[i][1])))
            .setNegativeButton("Close", null).show();
    }

    void leave() {
        if (refreshing) { afterPoll = this::leave; notice("Signing out…"); return; }
        if (busy) { notice("Wait for the current request to finish."); return; }
        reset(true);
    }

    void reset(boolean revoke) {
        afterPoll = null;
        if (!preview && !replaceStored(null)) { notice("Saved sign-in changed. Reopen 7CLI."); return; }
        String old = revoke ? token : null;
        if (revoke) draft = null;
        else if (input != null && handle != null) draft = captureDraft();
        input = null;
        rendered = null;
        preview = false;
        login = reply = null;
        token = handle = access = null;
        find = "";
        messages.clear();
        tags.clear();
        nextTagsAt = 0;
        home();
        schedule(0);
        if (old != null) worker.execute(() -> {
            try { call(HUB+"/cli/logout", new JSONObject(), old); }
            catch (Exception e) { main.post(() -> { if (!isDestroyed() && !busy && login == null && handle == null) notice("Signed out locally. Revocation unconfirmed."); }); }
        });
    }

    void submit() {
        String original = input.getText().toString();
        String text = original.trim();
        if (text.isEmpty()) return;
        JSONObject selected = reply;
        if (text.startsWith("//")) text = text.substring(1);
        else if (text.matches("(?is)/r(?:eply)?(?:\\s.*)?")) {
            String rest = text.replaceFirst("(?i)^/r(?:eply)?\\s*", "");
            String name = null;
            if (rest.startsWith("~") || rest.startsWith("@")) {
                String[] parts = rest.substring(1).split("\\s+", 2);
                name = parts[0];
                rest = parts.length == 2 ? parts[1] : "";
            }
            if (name != null || selected == null) selected = latest(messages, name, handle);
            if (selected == null) { notice("No matching message loaded."); return; }
            if (rest.isEmpty()) { select(selected); input.setText(""); return; }
            text = rest;
        } else if (text.startsWith("/")) {
            if (text.equals("/logout")) {
                new AlertDialog.Builder(this).setMessage(preview ? "Exit preview?" : "Sign out on this phone?")
                    .setPositiveButton("Yes", (d,i) -> leave()).setNegativeButton("Cancel", null).show();
                return;
            }
            if (text.equals("/help")) help();
            else if (text.equals("/find") || text.startsWith("/find ")) {
                follow = true;
                find = text.substring(5).trim().toLowerCase(Locale.ROOT);
                render();
            } else if (text.equals("/who")) {
                showWho();
            } else if (text.equals("/play")) {
                showPlay();
            } else { notice("Unknown command. Try /help."); return; }
            input.setText("");
            return;
        }
        if (preview) { notice("Preview only. No message sent."); return; }
        if (afterPoll != null || (busy && !refreshing)) { notice("Request already pending."); return; }
        String body = text;
        JSONObject recipient = selected, previous = reply;
        if (refreshing) {
            afterPoll = () -> send(original, body, recipient, previous);
            notice("Sending after refresh…");
        } else send(original, body, recipient, previous);
    }

    void send(String original, String text, JSONObject selected, JSONObject previous) {
        notice("Sending…");
        run(() -> {
            JSONObject payload = new JSONObject().put("text",text);
            if (selected != null) payload.put("reply_to_id", selected.getString("id"));
            request(payload);
            return () -> {
                if (input.getText().toString().startsWith(original)) input.getText().delete(0, original.length());
                if (reply == previous) { reply = null; target.setVisibility(View.GONE); }
                notice("");
                follow = true;
                if (!find.isEmpty()) { find = ""; render(); }
                scrollDown();
                schedule(0);
            };
        });
    }

    void start() {
        if (login != null) { openBrowser(); return; }
        if (busy) return;
        notice("Starting sign-in…");
        run(() -> {
            JSONObject ticket = call(HUB+"/cli/start", new JSONObject(), null);
            required(ticket,"code");
            required(ticket,"secret");
            long limit = System.currentTimeMillis() + Math.min(600,ticket.optInt("expiresIn",300))*1000L;
            persist(new JSONObject().put("ticket",ticket).put("deadline",limit));
            return () -> {
                login = ticket;
                deadline = limit;
                notice("Approve the code and return here.");
                showCode();
                if (active) openBrowser();
            };
        });
    }

    void update() {
        if (!active || preview || busy) return;
        if (login != null) {
            if (System.currentTimeMillis() >= deadline) { reset(false); notice("Code expired. Sign in again."); return; }
            JSONObject ticket = login;
            run(() -> {
                JSONObject result = call(HUB + "/cli/poll", new JSONObject().put("code",ticket.getString("code"))
                    .put("secret",ticket.getString("secret")), null);
                if ("expired".equals(result.optString("status"))) throw new Expired();
                if (!"ok".equals(result.optString("status"))) return () -> {};
                save(required(result,"cliToken"), required(result,"handle"));
                return () -> { login = null; chat(); schedule(0); };
            });
        } else if (token != null) {
            refreshing = true;
            run(() -> {
                List<JSONObject> sorted = page(request(null));
                Map<String, List<JSONObject>> nextTags = null;
                long nowMs = System.currentTimeMillis();
                if (nowMs >= nextTagsAt && !sorted.isEmpty()) {
                    nextTagsAt = nowMs + 30_000L;
                    try {
                        TreeSet<String> hs = new TreeSet<>();
                        for (JSONObject m : sorted) {
                            String h = author(m).toLowerCase(Locale.ROOT);
                            if (h.matches("^[a-z0-9_.-]{1,40}$")) hs.add(h);
                        }
                        if (!hs.isEmpty()) {
                            JSONArray arr = new JSONArray();
                            int count = 0;
                            for (String h : hs) { if (count++ >= 200) break; arr.put(h); }
                            JSONObject res = call(HUB + "/api/where", new JSONObject().put("handles", arr), null);
                            JSONObject where = res.optJSONObject("where");
                            if (where != null) {
                                nextTags = new HashMap<>();
                                Iterator<String> keys = where.keys();
                                while (keys.hasNext()) {
                                    String k = keys.next();
                                    JSONArray games = where.optJSONArray(k);
                                    if (games == null) continue;
                                    List<JSONObject> list = new ArrayList<>();
                                    for (int i = 0; i < games.length(); i++) {
                                        JSONObject g = games.optJSONObject(i);
                                        if (g != null) list.add(g);
                                    }
                                    if (!list.isEmpty()) nextTags.put(k.toLowerCase(Locale.ROOT), list);
                                }
                            }
                        }
                    } catch (Exception ignored) {}
                }
                final Map<String, List<JSONObject>> loadedTags = nextTags;
                String snapshot = sorted.toString();
                return () -> {
                    boolean changed = !snapshot.equals(rendered);
                    if (loadedTags != null) { tags = loadedTags; changed = true; }
                    if (changed) {
                        rendered = snapshot;
                        messages = sorted;
                        render();
                    }
                };
            });
        }
    }

    void finishRequest() {
        refreshing = false;
        busy = false;
        Runnable queued = afterPoll;
        afterPoll = null;
        if (queued != null) queued.run();
    }

    interface Job { Runnable work() throws Exception; }
    void run(Job job) {
        busy = true;
        main.removeCallbacks(tick);
        worker.execute(() -> {
            try {
                Runnable done = job.work();
                main.post(() -> {
                    if (isDestroyed()) return;
                    schedule(login != null ? 2000 : 4000);
                    done.run();
                    finishRequest();
                });
            } catch (Exception e) {
                main.post(() -> {
                    if (isDestroyed()) return;
                    if (e instanceof Expired) {
                        reset(false);
                        notice("Session expired. Sign in again.");
                    } else {
                        notice(e instanceof Problem ? e.getMessage() : "Connection failed. Try again.");
                        schedule(login != null ? 5000 : 30000);
                    }
                    finishRequest();
                });
            }
        });
    }

    static class Expired extends IOException {}
    static class Problem extends IOException { Problem(String message) { super(message); } }
    JSONObject request(JSONObject body) throws Exception {
        for (int attempt = 0; attempt < 2; attempt++) {
            if (access == null || until < System.currentTimeMillis()+60000) {
                JSONObject grant = call(HUB+"/cli/token",new JSONObject().put("silent",true),token);
                String fresh = text(grant, "cliToken", "");
                String bearer = required(grant,"token");
                if (!fresh.trim().isEmpty() && !fresh.equals(token)) save(required(grant,"cliToken"), handle);
                access = bearer;
                until = grant.optLong("until",System.currentTimeMillis()+240000);
            }
            try { return call(CHAT+(body == null ? "?limit=50" : ""), body, access); }
            catch (Expired e) { access = null; }
        }
        throw new Expired();
    }

    JSONObject call(String address, JSONObject body, String auth) throws Exception {
        HttpsURLConnection c = (HttpsURLConnection)new URL(address).openConnection();
        try {
            c.setInstanceFollowRedirects(false);
            c.setConnectTimeout(12000);
            c.setReadTimeout(12000);
            c.setUseCaches(false);
            c.setRequestProperty("User-Agent","7cli/0.3.3 (Android)");
            c.setRequestProperty("Accept","application/json");
            if (auth != null) c.setRequestProperty("Authorization","Bearer "+auth);
            if (body != null) {
                c.setDoOutput(true);
                c.setRequestProperty("Content-Type","application/json");
                byte[] data = body.toString().getBytes(StandardCharsets.UTF_8);
                c.setFixedLengthStreamingMode(data.length);
                try (OutputStream out = c.getOutputStream()) { out.write(data); }
            }
            int code = c.getResponseCode();
            if (code == 401 || (code == 404 && address.endsWith("/cli/poll"))) throw new Expired();
            if (code == 403) throw new Problem("Access denied. Check your connection or permissions.");
            if (code == 429) throw new Problem("Too many requests. Wait a moment.");
            if (code >= 500) throw new Problem("Server unavailable. Try again shortly.");
            if (code < 200 || code >= 300) throw new IOException();
            try (InputStream in = c.getInputStream(); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
                byte[] buf = new byte[8192];
                int n;
                while ((n = in.read(buf)) != -1) {
                    if (out.size()+n > 4*1024*1024) throw new IOException();
                    out.write(buf,0,n);
                }
                return out.size() == 0 ? new JSONObject() : new JSONObject(out.toString("UTF-8"));
            }
        } finally { c.disconnect(); }
    }
}
