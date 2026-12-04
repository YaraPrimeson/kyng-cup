"use client";

import { useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import type { Language } from "./i18n";

export const previewLabels = {
  en: { mode: "Admin preview", test: "Test tournament", all: "Public tournaments" },
  de: { mode: "Admin-Vorschau", test: "Testturnier", all: "Öffentliche Turniere" },
  uk: { mode: "Перегляд адміністратора", test: "Тестовий турнір", all: "Публічні турніри" },
  ru: { mode: "Админ-просмотр", test: "Тестовый турнир", all: "Публичные турниры" },
};

export function useAdminPreview() {
  const [organiser, setOrganiser] = useState("");
  const [enabled, setEnabled] = useState(false);
  useEffect(() => {
    let revision = 0;
    let timer: ReturnType<typeof setTimeout>;
    const { data } = supabase.auth.onAuthStateChange((_event, session) => {
      const request = ++revision;
      clearTimeout(timer);
      if (!session) { setOrganiser(""); setEnabled(false); return; }
      const user = session.user.id;
      // Run the RPC after the auth callback releases its lock.
      timer = setTimeout(async () => {
        const result = await supabase.rpc("is_global_admin");
        if (request !== revision) return;
        const allowed = !result.error && result.data === true;
        setOrganiser(allowed ? user : "");
        try { setEnabled(allowed && localStorage.getItem("kyng.preview." + user) === "1"); }
        catch { setEnabled(false); }
      }, 0);
    });
    return () => { revision++; clearTimeout(timer); data.subscription.unsubscribe(); };
  }, []);
  function toggle() {
    if (!organiser) return;
    try { localStorage.setItem("kyng.preview." + organiser, enabled ? "0" : "1"); } catch {}
    setEnabled(!enabled);
  }
  return { available: Boolean(organiser), enabled: Boolean(organiser) && enabled, toggle };
}

export function PreviewToggle({ preview, language }: { preview: ReturnType<typeof useAdminPreview>; language: Language }) {
  if (!preview.available) return null;
  return <label><input type="checkbox" checked={preview.enabled} onChange={preview.toggle} /> {previewLabels[language].mode}</label>;
}
