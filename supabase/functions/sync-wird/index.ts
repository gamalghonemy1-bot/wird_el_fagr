// يبني daily/<date>.json من ملفات الصوت في مجلد <date>/ داخل الـ bucket
// ارفع يومياً إلى bucket "sync-wird" (Public) داخل مجلد باسم التاريخ YYYY-MM-DD/ :
//   ayat  (الآيات)   tafsir  (التفسير)   hadith  (الحديث)
// الامتدادات المدعومة: mp3 m4a ogg wav aac
import { createClient } from "npm:@supabase/supabase-js@2";

const BUCKET = "sync-wird"; // يجب أن يطابق const bucket في lib/main.dart

const TRACKS = [
  { key: "ayat", title: "الآيات" },
  { key: "tafsir", title: "التفسير" },
  { key: "hadith", title: "الحديث الشريف" },
];

Deno.serve(async (req) => {
  const sb = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  // تاريخ اليوم بتوقيت القاهرة (يراعي التوقيت الصيفي)
  const date = new URL(req.url).searchParams.get("date") ??
    new Intl.DateTimeFormat("en-CA", { timeZone: "Africa/Cairo" }).format(new Date());
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) {
    return new Response(JSON.stringify({ error: "bad date" }), { status: 400 });
  }
  const folder = date; // مجلد التاريخ في جذر الـ bucket
  const { data: files } = await sb.storage.from(BUCKET).list(folder);
  const tracks = [];
  for (const t of TRACKS) {
    const f = files?.find((x: { name: string }) =>
      new RegExp(`^${t.key}\\.(mp3|m4a|ogg|wav|aac)$`, "i").test(x.name)
    );
    if (f) {
      const url = sb.storage.from(BUCKET).getPublicUrl(`${folder}/${f.name}`).data.publicUrl;
      tracks.push({ ...t, url });
    }
  }
  if (tracks.length === 0) {
    return new Response(JSON.stringify({ error: "no audio files for " + date }), { status: 404 });
  }
  const body = JSON.stringify({ date, tracks });
  const { error } = await sb.storage.from(BUCKET).upload(`daily/${date}.json`, body, {
    contentType: "application/json",
    upsert: true,
  });
  if (error) return new Response(error.message, { status: 500 });
  return new Response(body, { headers: { "content-type": "application/json" } });
});
