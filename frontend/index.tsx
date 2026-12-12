import { definePlugin, IconsModule } from "millennium";
import { statsBar as components } from "./stats-bar";

/** @ffi */
export const statsBar = {
  IconReload: components.IconReload,
};

export default definePlugin(() => ({
  title: "Game Icons Reload",
  icon: <IconsModule.HardDrive />,
}));