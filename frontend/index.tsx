import { definePlugin, Field, IconsModule } from "millennium";
import { statsBar } from "./stats-bar";
/** @ffi */
export { statsBar };

export default definePlugin(() => ({
  title: "Game Icons Reload",
  icon: <IconsModule.HardDrive />,
  content: (
    <Field
      label="Game Icons Reload"
      description="Open a game in your Steam Library and select Reload icon on the right side of the game stats bar. The plugin restores its original Windows desktop shortcut icon. Windows only; no game files are modified."
    />
  ),
}));
