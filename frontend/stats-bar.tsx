import { useRef, useState } from "react";
import { Focusable, IconsModule, playSectionClasses } from "millennium";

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
  "Reload game icon and repair its Windows desktop shortcut.";

function IconReload({ overview }: StatProps) {
  const appId = overview?.appid;

  if (!appId || !Number.isSafeInteger(appId) || appId <= 0) {
    return null;
  }

  return <ReloadButton key={appId} appId={appId} />;
}

function ReloadButton({ appId }: { appId: number }) {
  const [status, setStatus] = useState<Status>("idle");
  const [detail, setDetail] = useState(INITIAL_DETAIL);
  const busyRef = useRef(false);

  async function reload() {
    if (busyRef.current) return;

    busyRef.current = true;
    setStatus("loading");
    setDetail("Restoring game icon...");

    try {
      const raw = await backend.RepairIcon(appId);
      const result = readRepairResponse(raw);

      if (result.ok) {
        setDetail(
          result.shortcuts === 0
            ? "Game icon saved successfully."
            : "Game icon successfully restored."
        );
        setStatus("success");
      } else {
        setDetail("Failed to restore game icon. See console.");
        setStatus("error");

        console.error("Game Icons Reload:", result.message);
      }
    } catch (cause) {
      setDetail("Failed to restore game icon. See console.");
      setStatus("error");

      console.error("Game Icons Reload:", cause);
    } finally {
      busyRef.current = false;
    }
  }

  const tooltip = detail;

  return (
    <Focusable
      id={`steam-icon-reload-${appId}`}
      className={playSectionClasses.MenuButton}
      role="button"
      title={tooltip}
      aria-label="Reload game icon"
      aria-disabled={status === "loading"}
      onClick={() => void reload()}
      onActivate={() => void reload()}
    >
      <IconsModule.Reload aria-hidden="true" />
    </Focusable>
  );
}

export const statsBar = { IconReload };
