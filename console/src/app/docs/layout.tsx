import type { Metadata } from "next";
import { Collapsible } from "@/components/Collapsible";
import { DocsHeader } from "@/components/DocsHeader";
import { DocsPager } from "@/components/DocsPager";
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
          <div className={styles.sideInner}>
            <Collapsible label="Documentation menu" variant="inline">
              <DocsSidebar sections={docsNav} />
            </Collapsible>
          </div>
        </aside>
        <main id="main" tabIndex={-1} className={styles.main}>
          <article id="docs-article" className={article.article}>
            {children}
          </article>
          <DocsPager />
        </main>
        <aside className={styles.toc}>
          <Toc articleId="docs-article" />
        </aside>
      </div>
    </>
  );
}
