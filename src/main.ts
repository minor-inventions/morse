import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";

const status = document.querySelector<HTMLParagraphElement>("#status")!;
const show = (text: string) => (status.textContent = text);

listen<string>("status", (e) => show(e.payload));
invoke<string>("get_status").then(show);
