import type { Metadata } from "next";
import { DocsHeader } from "@/components/DocsHeader";
import { DocsSidebar } from "@/components/DocsSidebar";
import { SkipLink } from "@/components/SkipLink";
import { Toc } from "@/components/Toc";
import { docsNav } from "./nav";
import styles from "./layout.module.css";
import article from "./article.module.css";

export const metadata: Metadata = { title: { default: "Documentation", template: "%s | Assay documentation" } };

export default function DocsLayout({ children }: { children: React.ReactNode }) {
  return (
    <>
      <SkipLink />
      <DocsHeader />
      <div className={styles.grid}>
        <aside className={styles.side}>
          <details className={styles.menu} open>
            <summary>Documentation menu</summary>
            <DocsSidebar sections={docsNav} />
          </details>
        </aside>
        <main id="main" tabIndex={-1} className={styles.main}>
          <article id="docs-article" className={article.article}>
            {children}
          </article>
        </main>
        <aside className={styles.toc}>
          <Toc articleId="docs-article" />
        </aside>
      </div>
    </>
  );
}
