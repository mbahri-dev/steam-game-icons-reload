import { useEffect, useState } from "react";
import { playSectionClasses } from "millennium";

interface RepairResponse {
  ok: boolean;
  message: string;
  shortcuts?: number;
}

declare const backend: {
  RepairIcon: (app_id: number) => Promise<unknown>;
};

function readRepairResponse(raw: unknown): RepairResponse {
  let value: unknown = raw;

  for (let i = 0; i < 2 && typeof value === "string"; i++) {
    value = JSON.parse(value);
  }
  if (!value || typeof value !== "object") {
    throw new Error("Unexpected response format from the plugin backend.");
  }

  const result = value as Partial<RepairResponse>;
  if (typeof result.ok !== "boolean" || typeof result.message !== "string") {
    console.error("Game Icons Reload: unexpected backend response", value);
    throw new Error("The backend returned an invalid repair response.");
  }
  return result as RepairResponse;
}

interface StatProps {
  overview?: { appid: number };
}

type Status = "idle" | "loading" | "success" | "error";

const INITIAL_DETAIL =
  "Download the original Steam game icon and repair its desktop shortcut.";

function IconReload({ overview }: StatProps) {
  const appId = overview?.appid;
  const [status, setStatus] = useState<Status>("idle");
  const [detail, setDetail] = useState(INITIAL_DETAIL);
  const [hovered, setHovered] = useState(false);
  const [successText, setSuccessText] = useState("Restored");

  useEffect(() => {
    setStatus("idle");
    setDetail(INITIAL_DETAIL);
    setHovered(false);
  }, [appId]);

  if (!Number.isSafeInteger(appId) || !appId || appId <= 0) return null;

  async function reload() {
    if (!appId || status === "loading") return;
    setStatus("loading");
    setDetail("Downloading and verifying the Steam icon...");

    try {
      const raw = await backend.RepairIcon(appId);
      const result = readRepairResponse(raw);
      setDetail(result.message);

      if (result.ok) {
        setSuccessText(result.shortcuts === 0 ? "Saved ✓" : "Restored ✓");
        setStatus("success");
      } else {
        setStatus("error");
      }
    } catch (cause) {
      const reason = cause instanceof Error ? cause.message : String(cause);
      setDetail(`Plugin call failed: ${reason}`);
      setStatus("error");
      console.error("Game Icons Reload:", cause);
    }
  }

  const text = status === "loading" ? "Downloading..."
    : status === "success" ? successText
    : status === "error" ? "Error (hover)"
    : "Reload icon";
  const accent = status === "error" ? "#ffad9e"
    : status === "success" ? "#a7df8b"
    : "#66c0f4";

  return (
    <div
      id={`steam-icon-reload-${appId}`}
      className={`${playSectionClasses.GameStat} ${playSectionClasses.LastPlayed} Panel`}
      role="button"
      tabIndex={status === "loading" ? -1 : 0}
      title={detail}
      aria-label="Reload the icon for this Steam game"
      aria-disabled={status === "loading"}
      onClick={() => void reload()}
      onKeyDown={(event) => {
        if (event.key === "Enter" || event.key === " ") {
          event.preventDefault();
          void reload();
        }
      }}
      onMouseEnter={() => setHovered(true)}
      onMouseLeave={() => setHovered(false)}
      style={{
        order: 9999,
        marginLeft: "auto",
        flex: "0 0 auto",
        minWidth: "114px",
        maxWidth: "148px",
        boxSizing: "border-box",
        cursor: status === "loading" ? "wait" : "pointer",
        backgroundColor: hovered ? "rgba(102, 192, 244, 0.14)" : "rgba(102, 192, 244, 0.05)",
        boxShadow: `inset 0 -2px 0 ${accent}`,
        transition: "background-color 120ms ease",
        opacity: status === "loading" ? 0.7 : 1,
      }}
    >
      <div
        className={`${playSectionClasses.GameStatIcon} ${playSectionClasses.PlaytimeIcon}`}
        style={{ color: accent }}
      >
        <span aria-hidden="true" style={{ fontSize: "20px", lineHeight: "20px", color: accent }}>
          ↻
        </span>
      </div>
      <div className={playSectionClasses.GameStatRight}>
        <div className={playSectionClasses.PlayBarLabel} style={{ color: accent, whiteSpace: "nowrap" }}>
          GAME ICONS
        </div>
        <div
          className={`${playSectionClasses.PlayBarDetailLabel} ${playSectionClasses.LastPlayedInfo}`}
          style={{ color: accent, whiteSpace: "nowrap" }}
          role="status"
        >
          {text}
        </div>
      </div>
    </div>
  );
}

export const statsBar = { IconReload };
