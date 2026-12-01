"use client";
import { useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import "./guide.css";

type Guide = { content: { title: string; intro: string; path: string; before: string; sections: { title: string; steps: string[]; result: string }[]; note: string; caption: string }; image_data: string | null };
export default function AdminGuide() {
  const [guide, setGuide] = useState<Guide | null>(null);
  const [status, setStatus] = useState("Проверяем доступ…");
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let active = true, version = 0;
    async function load() {
      const current = ++version;
      setGuide(null); setStatus("Проверяем доступ…");
      try {
        const { data, error } = await supabase.auth.getUser();
        if (!active || current !== version) return;
        if (error || !data.user) { setStatus("Войдите в админку, чтобы открыть инструкцию."); return; }
        const result = await supabase.from("admin_guides").select("content,image_data").eq("slug", "participants").maybeSingle();
        if (!active || current !== version) return;
        if (result.error) throw result.error;
        if (!result.data) { setStatus("Инструкция доступна только одобренным администраторам."); return; }
        setGuide(result.data as Guide);
      } catch { if (active && current === version) setStatus("Не удалось загрузить инструкцию. Попробуйте ещё раз."); }
    }
    void load();
    const { data: listener } = supabase.auth.onAuthStateChange(() => {
      // Clear protected content immediately; defer requests outside the auth callback.
      ++version; setGuide(null); setStatus("Проверяем доступ…");
      window.setTimeout(() => { if (active) void load(); }, 0);
    });
    const focus = () => { void load(); };
    window.addEventListener("focus", focus);
    return () => { active = false; ++version; listener.subscription.unsubscribe(); window.removeEventListener("focus", focus); };
  }, [attempt]);
  const c = guide?.content;
  return <main className="admin-guide" lang="ru">
    <header className="guide-nav"><a href="../">KYNG CUP <span>/ Админка</span></a><span>Инструкция</span></header>
    {!c ? <section className="guide-access"><h1>База знаний</h1><p role="status">{status}</p><a href="../">Войти в админку</a><button type="button" onClick={() => setAttempt(v => v + 1)}>Повторить проверку</button></section> : <>
      <div className="guide-heading"><span className="guide-eyebrow">01 / УЧАСТНИКИ · 1 МИНУТА</span><h1>{c.title}</h1><p>{c.intro}</p></div>
      <p className="guide-path">{c.path}</p>
      <aside className="guide-before"><strong>Перед началом</strong><p>{c.before}</p></aside>
      <div className={`guide-columns${guide?.image_data ? "" : " guide-text-only"}`}><div>{c.sections.map((section, i) => <section className="guide-section" key={section.title}><div className="guide-section-title"><span>{i + 1}</span><h2>{section.title}</h2></div><ol>{section.steps.map(step => <li key={step}>{step}</li>)}</ol><p className="guide-result"><strong>Результат:</strong> {section.result}</p></section>)}</div>
      {guide?.image_data && <figure><a href={guide.image_data} target="_blank" rel="noreferrer" aria-label="Открыть скриншот крупнее"><img src={guide.image_data} alt={c.caption} /></a><figcaption>{c.caption} Нажмите, чтобы увеличить.</figcaption></figure>}</div>
      <aside className="guide-note"><strong>Если действие недоступно</strong><p>{c.note}</p></aside>
      <footer><a href="../">Вернуться в админку</a><span>KYNG CUP · Краткий справочник</span></footer>
    </>}
  </main>;
}
