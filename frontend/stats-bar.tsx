import { useEffect, useState } from "react";
import { playSectionClasses } from "millennium";

type RepairResponse = {
  ok: boolean;
  message: string;
  source?: string;
  shortcuts?: number;
};

// @ffi function RepairIcon(app_id: number): string
// Starlight automatically generates the typed `backend` FFI binding from Lua.
declare const backend: {
  RepairIcon: (app_id: number) => Promise<string>;
};

interface StatProps {
  overview?: { appid: number; app_type?: number };
}

function IconReload({ overview }: StatProps) {
  const appId = overview?.appid;
  const [loading, setLoading] = useState(false);
  const [message, setMessage] = useState("Icon neu laden");
  const [error, setError] = useState(false);
  const [detail, setDetail] = useState("Originales Steam-Spiel-Icon neu herunterladen und Desktop-Verknüpfung reparieren");

  useEffect(() => {
    setMessage("Icon neu laden");
    setError(false);
    setDetail("Originales Steam-Spiel-Icon neu herunterladen und Desktop-Verknüpfung reparieren");
  }, [appId]);

  if (!Number.isSafeInteger(appId) || !appId || appId <= 0) return null;

  async function reload() {
    if (!appId || loading) return;
    setLoading(true);
    setError(false);
    setMessage("Lade Icon …");
    try {
      const raw = await backend.RepairIcon(appId);
      const result: RepairResponse = JSON.parse(raw);
      if (!result.ok) {
        setError(true);
        setMessage("Fehler – Details bei Hover");
      } else {
        setMessage(result.shortcuts === 0 ? "Icon gespeichert" : "Icon repariert ✓");
      }
      setDetail(result.message);
    } catch (cause) {
      setError(true);
      setMessage("Icon-Fehler");
      setDetail(`Plugin-Aufruf fehlgeschlagen: ${String(cause)}`);
      console.error("Steam Icon Reload:", cause);
    } finally {
      setLoading(false);
    }
  }

  return (
    <div
      id={`steam-icon-reload-${appId}`}
      className={`${playSectionClasses.GameStat} ${playSectionClasses.LastPlayed} Panel`}
      role="button"
      tabIndex={0}
      title={detail}
      onClick={reload}
      onKeyDown={(e) => {
        if (e.key === "Enter" || e.key === " ") {
          e.preventDefault();
          void reload();
        }
      }}
      aria-disabled={loading}
      style={{ cursor: loading ? "wait" : "pointer", opacity: loading ? 0.65 : 1 }}
    >
      <div className={`${playSectionClasses.GameStatIcon} ${playSectionClasses.PlaytimeIcon}`}>
        <span aria-hidden="true" style={{ fontSize: "21px", lineHeight: "20px" }}>↻</span>
      </div>
      <div className={playSectionClasses.GameStatRight}>
        <div className={playSectionClasses.PlayBarLabel}>STEAM ICON</div>
        <div
          className={`${playSectionClasses.PlayBarDetailLabel} ${playSectionClasses.LastPlayedInfo}`}
          style={{ color: error ? "#ff9f87" : undefined, whiteSpace: "nowrap" }}
        >
          {message}
        </div>
      </div>
    </div>
  );
}

export const statsBar = { IconReload };
