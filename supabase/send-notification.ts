import { createClient } from "npm:@supabase/supabase-js@2";
import { SignJWT, importPKCS8 } from "npm:jose@5";

const sa = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT")!);

async function getAccessToken(): Promise<string> {
  const key = await importPKCS8(sa.private_key, "RS256");
  const jwt = await new SignJWT({
    scope: "https://www.googleapis.com/auth/firebase.messaging",
  })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email)
    .setSubject(sa.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt()
    .setExpirationTime("1h")
    .sign(key);

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  const data = await res.json();
  if (!data.access_token) {
    throw new Error("Google token error: " + JSON.stringify(data));
  }
  return data.access_token;
}

Deno.serve(async (req) => {
  try {
    const payload = await req.json();
    const m = payload.record;
    if (payload.type !== "INSERT" || !m) return new Response("ignored");

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // প্রেরক বাদে বাকি সবার টোকেন
    const { data: rows, error } = await supabase
      .from("device_tokens")
      .select("token")
      .neq("user_id", m.user_id);
    if (error) throw error;
    if (!rows || rows.length === 0) return new Response("no tokens");

    const accessToken = await getAccessToken();
    const url =
      `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
    const text = String(m.content ?? "");
    const body = text.length > 150 ? text.slice(0, 150) + "…" : text;

    await Promise.all(rows.map(async ({ token }) => {
      const r = await fetch(url, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token,
            notification: { title: m.username, body },
            android: { priority: "HIGH" },
          },
        }),
      });
      if (!r.ok) {
        const errText = await r.text();
        if (r.status === 404 || errText.includes("UNREGISTERED")) {
          await supabase.from("device_tokens").delete().eq("token", token);
        } else {
          console.error("FCM error:", r.status, errText);
        }
      }
    }));

    return new Response("ok");
  } catch (e) {
    console.error(e);
    return new Response(String(e), { status: 500 });
  }
});
