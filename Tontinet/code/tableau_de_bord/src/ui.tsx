// Éléments d'interface communs : cartes, tuiles de chiffres, pastilles d'état,
// boutons, champs, fenêtre modale.
import { X } from 'lucide-react'
import { useEffect, type ReactNode } from 'react'

export const cx = (...c: (string | false | null | undefined)[]) => c.filter(Boolean).join(' ')

export function Carte({ titre, sousTitre, action, children, className }: {
  titre?: ReactNode; sousTitre?: ReactNode; action?: ReactNode; children: ReactNode; className?: string
}) {
  return (
    <section className={cx('rounded-2xl border border-bordure bg-carte p-5 shadow-[0_1px_2px_rgb(0_0_0/0.04)]', className)}>
      {(titre || action) && (
        <header className="mb-4 flex items-start justify-between gap-3">
          <div>
            {titre && <h2 className="text-[15px] font-semibold tracking-tight">{titre}</h2>}
            {sousTitre && <p className="mt-0.5 text-sm text-attenue">{sousTitre}</p>}
          </div>
          {action}
        </header>
      )}
      {children}
    </section>
  )
}

export type Ton = 'primaire' | 'succes' | 'attente' | 'alerte' | 'neutre'

const tons: Record<Ton, string> = {
  primaire: 'text-primaire bg-primaire/12',
  succes: 'text-succes bg-succes/14',
  attente: 'text-attente bg-attente/16',
  alerte: 'text-alerte bg-alerte/14',
  neutre: 'text-attenue bg-attenue/12',
}

/** État avec icône + texte (jamais la couleur seule). */
export function Pastille({ ton, icone, children }: { ton: Ton; icone?: ReactNode; children: ReactNode }) {
  return (
    <span className={cx('inline-flex items-center gap-1.5 rounded-full px-2.5 py-0.5 text-xs font-semibold whitespace-nowrap', tons[ton])}>
      {icone}
      {children}
    </span>
  )
}

export function Bouton({ variante = 'plein', carre, className, ...p }: React.ButtonHTMLAttributes<HTMLButtonElement> & {
  variante?: 'plein' | 'contour' | 'discret' | 'danger'
  carre?: boolean // bouton d'icône seule, 40 × 40
}) {
  return (
    <button
      {...p}
      className={cx(
        'inline-flex h-10 shrink-0 items-center justify-center gap-2 rounded-xl text-sm font-semibold transition',
        carre ? 'w-10' : 'px-4',
        'focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primaire disabled:cursor-not-allowed disabled:opacity-50',
        variante === 'plein' && 'bg-primaire text-white hover:brightness-110 dark:text-[#06231a]',
        variante === 'contour' && 'border border-bordure bg-carte hover:bg-primaire/8',
        variante === 'discret' && 'text-attenue hover:bg-primaire/8 hover:text-encre',
        variante === 'danger' && 'bg-alerte text-white hover:brightness-110',
        className,
      )}
    />
  )
}

export function Champ({ libelle, aide, erreur, children }: { libelle: string; aide?: string; erreur?: string; children: ReactNode }) {
  return (
    <label className="block">
      <span className="mb-1.5 block text-sm font-medium">{libelle}</span>
      {children}
      {aide && !erreur && <span className="mt-1 block text-xs text-attenue">{aide}</span>}
      {erreur && <span className="mt-1 block text-xs text-alerte">{erreur}</span>}
    </label>
  )
}

export const styleSaisie =
  'h-10 w-full rounded-xl border border-bordure bg-fond px-3 text-sm outline-none transition placeholder:text-attenue/70 focus:border-primaire focus:ring-2 focus:ring-primaire/20'

export function Modale({ titre, ouverte, fermer, children, large }: {
  titre: string; ouverte: boolean; fermer: () => void; children: ReactNode; large?: boolean
}) {
  useEffect(() => {
    if (!ouverte) return
    const touche = (e: KeyboardEvent) => e.key === 'Escape' && fermer()
    addEventListener('keydown', touche)
    return () => removeEventListener('keydown', touche)
  }, [ouverte, fermer])
  if (!ouverte) return null
  return (
    <div className="fixed inset-0 z-50 grid place-items-center bg-black/40 p-4 backdrop-blur-[2px]" onMouseDown={fermer}>
      <div
        role="dialog"
        aria-modal="true"
        aria-label={titre}
        className={cx('arrivee w-full rounded-2xl border border-bordure bg-carte p-6 shadow-2xl', large ? 'max-w-3xl' : 'max-w-md')}
        onMouseDown={(e) => e.stopPropagation()}
      >
        <div className="mb-5 flex items-center justify-between">
          <h2 className="text-lg font-semibold">{titre}</h2>
          <button onClick={fermer} className="rounded-lg p-1.5 text-attenue hover:bg-primaire/8" aria-label="Fermer">
            <X size={18} />
          </button>
        </div>
        {children}
      </div>
    </div>
  )
}

/** Initiales dans un rond ; [accent] : orange plein (maquette), pour les bannières vertes. */
export function Avatar({ nom, taille = 36, accent }: { nom: string; taille?: number; accent?: boolean }) {
  const mots = nom.trim().split(/\s+/).filter(Boolean)
  const init = (mots.length > 1 ? mots[0][0] + mots[1][0] : (mots[0] ?? '?').slice(0, 2)).toUpperCase()
  return (
    <span
      className={cx('grid shrink-0 place-items-center rounded-full font-semibold', accent ? 'bg-or text-white' : 'bg-primaire/12 text-primaire')}
      style={{ width: taille, height: taille, fontSize: taille * 0.36 }}
    >
      {init}
    </span>
  )
}

/** Barre de progression fine. */
export function Progression({ part, ton = 'primaire', hauteur = 8 }: { part: number; ton?: Ton; hauteur?: number }) {
  const couleur = { primaire: 'bg-primaire', succes: 'bg-succes', attente: 'bg-attente', alerte: 'bg-alerte', neutre: 'bg-attenue' }[ton]
  return (
    <div className="w-full overflow-hidden rounded-full bg-bordure" style={{ height: hauteur }}>
      <div className={cx('h-full rounded-full transition-[width] duration-700', couleur)} style={{ width: `${Math.min(100, Math.max(0, part * 100))}%` }} />
    </div>
  )
}

export function Vide({ icone, titre, texte }: { icone: ReactNode; titre: string; texte?: string }) {
  return (
    <div className="flex flex-col items-center px-6 py-10 text-center">
      <div className="mb-3 grid size-12 place-items-center rounded-full bg-primaire/10 text-primaire">{icone}</div>
      <p className="font-semibold">{titre}</p>
      {texte && <p className="mt-1 max-w-sm text-sm text-attenue">{texte}</p>}
    </div>
  )
}

/** Panneau latéral (fiche d'un membre…), à droite de l'écran. */
export function Tiroir({ ouvert, fermer, children, largeur = 480 }: { ouvert: boolean; fermer: () => void; children: ReactNode; largeur?: number }) {
  useEffect(() => {
    if (!ouvert) return
    const touche = (e: KeyboardEvent) => e.key === 'Escape' && fermer()
    addEventListener('keydown', touche)
    return () => removeEventListener('keydown', touche)
  }, [ouvert, fermer])
  if (!ouvert) return null
  return (
    <div className="fixed inset-0 z-40 bg-black/30 backdrop-blur-[1px]" onMouseDown={fermer}>
      <aside
        role="dialog"
        aria-modal="true"
        className="glisse defile absolute top-0 right-0 h-full overflow-y-auto border-l border-bordure bg-fond shadow-2xl"
        style={{ width: `min(${largeur}px, 100vw)` }}
        onMouseDown={(e) => e.stopPropagation()}
      >
        <button onClick={fermer} className="absolute top-4 right-4 z-10 rounded-lg bg-black/10 p-1.5 text-white hover:bg-black/20" aria-label="Fermer">
          <X size={18} />
        </button>
        {children}
      </aside>
    </div>
  )
}

/** Pile d'avatars (membres d'une tontine). */
export function PileAvatars({ noms, max = 5, taille = 30 }: { noms: string[]; max?: number; taille?: number }) {
  const reste = noms.length - max
  return (
    <div className="flex -space-x-1.5">
      {noms.slice(0, max).map((n, i) => (
        <span key={i} className="rounded-full ring-2 ring-carte"><Avatar nom={n} taille={taille} /></span>
      ))}
      {reste > 0 && (
        <span className="grid place-items-center rounded-full bg-bordure text-xs font-semibold text-attenue ring-2 ring-carte" style={{ width: taille, height: taille }}>
          +{reste}
        </span>
      )}
    </div>
  )
}
