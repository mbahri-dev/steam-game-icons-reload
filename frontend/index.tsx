import { definePlugin, Field, IconsModule } from "millennium";
import { statsBar } from "./stats-bar";

/** @ffi */
export { statsBar };

export default definePlugin(() => ({
  title: "Steam Icon Reload",
  icon: <IconsModule.HardDrive />,
  content: (
    <Field
      label="Steam Icon Reload"
      description="Öffne ein Steam-Spiel in der Bibliothek. Neben Spielzeit findest du 'Icon neu laden'. Das Plugin stellt das originale Windows-Icon der Desktop-Verknüpfung wieder her. Windows-only; keine Spieldateien werden verändert."
    />
  ),
}));
