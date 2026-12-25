// My Track Evo — почтовые оповещения о дедлайнах и распорядке дня.
// Вызывается каждую минуту через pg_cron + pg_net (см. supabase/notifications_setup.sql).
// Секреты функции (Dashboard -> Edge Functions -> Secrets):
//   SMTP_HOST (по умолчанию smtp.gmail.com), SMTP_PORT (465),
//   SMTP_USER, SMTP_PASS — те же Gmail + пароль приложения, что в Auth SMTP.
// SUPABASE_URL и SUPABASE_SERVICE_ROLE_KEY подставляются автоматически.
import { createClient } from "npm:@supabase/supabase-js@2";
import nodemailer from "npm:nodemailer@6";

const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const supabase = createClient(Deno.env.get("SUPABASE_URL")!, serviceRoleKey);

function fmt(d: Date, offsetMinutes: number): string {
  const t = new Date(d.getTime() + offsetMinutes * 60000);
  const two = (n: number) => String(n).padStart(2, "0");
  return (
    `${two(t.getUTCDate())}.${two(t.getUTCMonth() + 1)}.${t.getUTCFullYear()} ` +
    `${two(t.getUTCHours())}:${two(t.getUTCMinutes())}`
  );
}

Deno.serve(async (req) => {
  // Вызов разрешён только серверу (pg_cron несёт service_role-ключ).
  if (req.headers.get("Authorization") !== `Bearer ${serviceRoleKey}`) {
    return new Response("Unauthorized", { status: 401 });
  }
  const smtpUser = Deno.env.get("SMTP_USER");
  const smtpPass = Deno.env.get("SMTP_PASS");
  if (!smtpUser || !smtpPass) {
    return Response.json(
      { error: "SMTP_USER/SMTP_PASS не заданы в секретах функции" },
      { status: 500 },
    );
  }
  const transporter = nodemailer.createTransport({
    host: Deno.env.get("SMTP_HOST") ?? "smtp.gmail.com",
    port: Number(Deno.env.get("SMTP_PORT") ?? "465"),
    secure: (Deno.env.get("SMTP_SECURE") ?? "true") === "true",
    auth: { user: smtpUser, pass: smtpPass },
  });

  const now = new Date();
  const { data: settings, error } = await supabase
    .from("notification_settings")
    .select("*")
    .or("deadline_email.eq.true,schedule_email.eq.true");
  if (error) return Response.json({ error: error.message }, { status: 500 });

  let sent = 0;
  for (const s of settings ?? []) {
    const { data: userData } = await supabase.auth.admin.getUserById(s.user_id);
    const email = userData?.user?.email;
    if (!email) continue;

    const { data: cards } = await supabase
      .from("cards")
      .select("id,title,description,status,deadline,schedule_start,section_id")
      .eq("user_id", s.user_id)
      .is("archived_at", null);
    if (!cards?.length) continue;

    const { data: sections } = await supabase
      .from("sections")
      .select("id,name")
      .eq("user_id", s.user_id);
    const sectionName = new Map((sections ?? []).map((x) => [x.id, x.name]));

    // Занимает строку журнала; если она уже есть — оповещение отправлено ранее.
    const claim = async (cardId: string, kind: string, dueAt: Date) => {
      const { data } = await supabase
        .from("notification_log")
        .upsert(
          {
            user_id: s.user_id,
            card_id: cardId,
            kind,
            channel: "email",
            due_at: dueAt.toISOString(),
          },
          {
            onConflict: "card_id,kind,channel,due_at",
            ignoreDuplicates: true,
          },
        )
        .select();
      return (data?.length ?? 0) > 0;
    };
    const unclaim = (cardId: string, kind: string, dueAt: Date) =>
      supabase
        .from("notification_log")
        .delete()
        .eq("card_id", cardId)
        .eq("kind", kind)
        .eq("channel", "email")
        .eq("due_at", dueAt.toISOString());

    const send = async (subject: string, text: string) => {
      await transporter.sendMail({
        from: smtpUser,
        to: email,
        subject,
        text,
      });
      sent++;
    };

    for (const card of cards) {
      const section = sectionName.get(card.section_id) ?? "";
      const desc = card.description ? `\n\n${card.description}` : "";

      // Дедлайн: одно напоминание за заданное время до срока.
      if (s.deadline_email && card.deadline && card.status !== "done") {
        const due = new Date(card.deadline);
        const remindAt = new Date(
          due.getTime() - s.deadline_remind_minutes * 60000,
        );
        if (remindAt <= now && now < due && await claim(card.id, "deadline", due)) {
          try {
            await send(
              `Дедлайн: ${card.title || "Без названия"}`,
              `Напоминание о дедлайне карточки «${card.title || "Без названия"}»` +
                (section ? ` (раздел «${section}»)` : "") +
                `.\nДедлайн: ${fmt(due, s.tz_offset_minutes)}.${desc}\n\n— My Track Evo`,
            );
          } catch (e) {
            await unclaim(card.id, "deadline", due);
            console.error("deadline send failed", card.id, e);
          }
        }
      }

      // Распорядок дня: ежедневное напоминание перед началом карточки.
      if (s.schedule_email && card.schedule_start != null) {
        const offsetMs = s.tz_offset_minutes * 60000;
        const localNow = new Date(now.getTime() + offsetMs);
        const localMidnight = Date.UTC(
          localNow.getUTCFullYear(),
          localNow.getUTCMonth(),
          localNow.getUTCDate(),
        );
        const due = new Date(
          localMidnight + card.schedule_start * 60000 - offsetMs,
        );
        const remindAt = new Date(
          due.getTime() - s.schedule_remind_minutes * 60000,
        );
        if (remindAt <= now && now < due && await claim(card.id, "schedule", due)) {
          try {
            const hh = String(Math.floor(card.schedule_start / 60) % 24).padStart(2, "0");
            const mm = String(card.schedule_start % 60).padStart(2, "0");
            await send(
              `Распорядок дня: ${card.title || "Без названия"}`,
              `Сегодня в ${hh}:${mm} по распорядку дня начинается карточка ` +
                `«${card.title || "Без названия"}»` +
                (section ? ` (раздел «${section}»)` : "") +
                `. ${desc}\n\n— My Track Evo`,
            );
          } catch (e) {
            await unclaim(card.id, "schedule", due);
            console.error("schedule send failed", card.id, e);
          }
        }
      }
    }
  }
  return Response.json({ sent });
});
