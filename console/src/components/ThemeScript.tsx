// Applies a saved theme choice before first paint, so a manual dark or light choice does not flash.
// Without a saved choice the CSS follows prefers-color-scheme. Storage access is guarded: it can throw
// in private windows or with site data blocked, and the page must render either way.
const script = `try{var t=localStorage.getItem("assay-theme");if(t==="light"||t==="dark")document.documentElement.dataset.theme=t}catch(e){}`;

export function ThemeScript() {
  return <script dangerouslySetInnerHTML={{ __html: script }} />;
}
