package quest.dexedrne.sevenduo;

import java.net.URI;
import java.util.*;
import org.json.*;

final class Chat {
    static String text(JSONObject object, String key, String fallback) {
        return object == null || object.isNull(key) ? fallback : object.optString(key, fallback);
    }

    static String required(JSONObject object, String key) throws JSONException {
        Object value = object.get(key);
        if (!(value instanceof String) || ((String)value).trim().isEmpty()) throw new JSONException("Missing " + key);
        return (String)value;
    }

    static String author(JSONObject message) {
        JSONObject a = message.optJSONObject("author");
        return text(a, "handle", text(a, "username", "unknown"));
    }

    static List<JSONObject> page(JSONObject result) throws JSONException {
        JSONObject data = result.optJSONObject("data");
        JSONArray items = (data == null ? result : data).getJSONArray("messages");
        Map<String,JSONObject> sorted = new TreeMap<>(Comparator.comparingInt(String::length).thenComparing(String::compareTo));
        for (int i=0; i<items.length(); i++) {
            JSONObject m = items.optJSONObject(i);
            String id = text(m, "id", "");
            if (!id.isEmpty()) sorted.put(id, m);
        }
        return new ArrayList<>(sorted.values());
    }

    static JSONObject latest(List<JSONObject> messages, String name, String me) {
        for (int i=messages.size()-1; i>=0; i--) {
            JSONObject m = messages.get(i);
            if (name == null ? !author(m).equalsIgnoreCase(me) : author(m).equalsIgnoreCase(name)) return m;
        }
        return null;
    }

    static URI media(JSONObject item) {
        String raw = text(item, "url", text(item, "thumbnail_url", "")).trim();
        if (raw.isEmpty()) return null;
        try {
            URI link = URI.create("https://www.remilia.net/").resolve(raw);
            if ("https".equals(link.getScheme()) && link.getHost() != null && link.getUserInfo() == null) return link;
        } catch (IllegalArgumentException ignored) {}
        return null;
    }

    static String cleanText(String s) {
        if (s == null) return "";
        return s.replaceAll("[\\x00-\\x1f\\x7f-\\x9f]", " ").replaceAll("\\s+", " ").trim();
    }

    static URI joinURL(JSONObject game) {
        if (game == null) return null;
        JSONArray party = game.optJSONArray("party");
        if (party != null && party.length() == 2) {
            int cur = party.optInt(0, -1), max = party.optInt(1, -1);
            if (cur >= 0 && max >= 0 && cur >= max) return null;
        }
        String baseRaw = text(game, "url", "").trim();
        String joinRaw = text(game, "join", "").trim();
        if (baseRaw.isEmpty() || joinRaw.isEmpty() || joinRaw.startsWith("//") || joinRaw.contains("\\")) return null;
        for (int i = 0; i < joinRaw.length(); i++) {
            char ch = joinRaw.charAt(i);
            if (ch <= 0x20 || ch == 0x7f || (ch >= 0x80 && ch <= 0x9f)) return null;
        }
        try {
            URI base = URI.create(baseRaw);
            if (!"https".equalsIgnoreCase(base.getScheme()) || base.getHost() == null || base.getUserInfo() != null) return null;
            URI link = base.resolve(joinRaw);
            int basePort = base.getPort() == -1 ? 443 : base.getPort();
            int linkPort = link.getPort() == -1 ? 443 : link.getPort();
            if (!"https".equalsIgnoreCase(link.getScheme())
                || link.getHost() == null
                || !link.getHost().equalsIgnoreCase(base.getHost())
                || linkPort != basePort
                || link.getUserInfo() != null) return null;
            return link;
        } catch (IllegalArgumentException ignored) {
            return null;
        }
    }

    static String richMeta(JSONObject game, long nowMs) {
        if (game == null) return "";
        List<String> bits = new ArrayList<>();
        String doing = cleanText(text(game, "doing", ""));
        if (!doing.isEmpty()) bits.add(doing);
        JSONArray party = game.optJSONArray("party");
        if (party != null && party.length() == 2) {
            int cur = party.optInt(0, -1), max = party.optInt(1, -1);
            if (cur >= 0 && max > 0) bits.add("(" + cur + "/" + max + ")");
        }
        long since = game.optLong("since", 0L);
        if (since > 0 && nowMs > since) {
            long mins = (nowMs - since) / 60_000L;
            if (mins >= 1) bits.add(mins < 60 ? mins + "m" : (mins / 60) + "h");
        }
        return String.join(" ", bits);
    }

    static int parseHexColor(String hex, int fallback) {
        if (hex == null || !hex.matches("^#[0-9a-fA-F]{6}$")) return fallback;
        return 0xff000000 | Integer.parseInt(hex.substring(1), 16);
    }
}
