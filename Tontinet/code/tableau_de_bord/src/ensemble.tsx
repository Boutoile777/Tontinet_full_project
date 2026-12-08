// Vue d'ensemble (remplit l'écran) et liste des tontines.
import {
  AlertTriangle, ArrowRight, Banknote, CheckCircle2, Coins, Plus, Receipt, Trophy, UserPlus, Wallet,
} from 'lucide-react'
import { useState, type ReactNode } from 'react'
import { activite, comptees, francs, nomMembre, rythme } from './calculs'
import type { Donnees } from './donnees'
import { CreerTontine, FormCollecteur } from './formulaires'
import { CourbeEncaisse } from './graphiques'
import { FilEnDirect, aTraiter } from './pages'
import type { Evenement, VueTontine } from './types'
import { Bouton, Carte, Pastille, PileAvatars, Progression, Vide, cx } from './ui'

type Recharger = () => void
const aller = (chemin: string) => { location.hash = chemin }

// ================================================================ vue d'ensemble
export function VueEnsemble({ d, fil, recharger }: { d: Donnees; fil: Evenement[]; recharger: Recharger }) {
  const [creerTontine, setCreerTontine] = useState(false)
  const [creerCollecteur, setCreerCollecteur] = useState(false)
  const toutes = d.tontines.flatMap((v) => comptees(v.cotisations))
  const jours = activite(d.tontines.flatMap((v) => v.cotisations))
  const aujourdHui = jours[jours.length - 1]
  const semaine = jours.slice(-7).reduce((s, j) => s + j.montant, 0)
  const actives = d.tontines.filter((v) => v.tontine.phase === 'LANCEE')
  const verse = d.tontines.reduce((s, v) => s + v.tontine.tours.filter((t) => t.etat === 'VERSE').length * v.tontine.montant * v.tontine.nb_membres, 0)
  const n = aTraiter(d)
  const date = new Date().toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })
  const premiere = actives[0]
  const cour = premiere?.tontine.tour_courant
  const detail = cour ? premiere?.tours[cour] : undefined

  return (
    <div className="flex flex-1 flex-col gap-6 xl:h-full">
      {/* ---- bandeau d'accueil */}
      <section className="relative shrink-0 overflow-hidden rounded-3xl bg-gradient-to-br from-nuit via-nuit-2 to-primaire dark:to-[#0e5a43] p-5 text-white shadow-lg md:px-6">
        <div className="pointer-events-none absolute -top-20 -right-10 size-72 rounded-full bg-white/6" />
        <div className="pointer-events-none absolute -bottom-28 right-52 size-64 rounded-full bg-or/10" />
        <div className="relative flex flex-wrap items-start justify-between gap-4">
          <div>
            <h2 className="text-2xl font-bold tracking-tight">Bonjour 👋 <span className="ml-2 align-middle text-sm font-normal text-white/55 first-letter:uppercase">{date}</span></h2>
            <p className="mt-1 max-w-xl text-white/75">
              {premiere && cour && detail
                ? <>Tour {cour} de <b className="text-white">{premiere.tontine.nom}</b> : {detail.payes.length} membre(s) sur {premiere.tontine.nb_membres} ont payé{n ? <>, et <b className="text-or">{n} élément(s)</b> demandent votre attention.</> : '.'}</>
                : d.tontines.length ? 'Voici où en sont vos tontines.' : 'Créez votre première tontine pour commencer.'}
            </p>
          </div>
          <div className="flex gap-2">
            <button onClick={() => setCreerTontine(true)} className="inline-flex h-10 items-center gap-2 rounded-xl bg-white px-4 text-sm font-semibold text-nuit shadow transition hover:bg-white/90">
              <Plus size={16} /> Nouvelle tontine
            </button>
            <button onClick={() => setCreerCollecteur(true)} className="inline-flex h-10 items-center gap-2 rounded-xl bg-white/12 px-4 text-sm font-semibold text-white ring-1 ring-white/20 transition hover:bg-white/20">
              <UserPlus size={16} /> Nouveau collecteur
            </button>
          </div>
        </div>
        <div className="relative mt-4 grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-5">
          <Stat icone={<Wallet size={18} />} libelle="Tontines en cours" valeur={actives.length} detail={`${d.tontines.length} au total`} />
          <Stat icone={<Coins size={18} />} libelle="Total encaissé" valeur={francs(toutes.reduce((s, c) => s + c.montant, 0))} detail={`${toutes.length} cotisations`} />
          <Stat icone={<Banknote size={18} />} libelle="Versé aux bénéficiaires" valeur={francs(verse)} detail="cagnottes payées" />
          <Stat icone={<Receipt size={18} />} libelle="Aujourd’hui" valeur={francs(aujourdHui?.montant ?? 0)} detail={`${aujourdHui?.nombre ?? 0} saisie(s) · ${francs(semaine)} sur 7 j`} />
          <Stat icone={n ? <AlertTriangle size={18} /> : <CheckCircle2 size={18} />} libelle="À traiter" valeur={n} detail={n ? 'voir la liste' : 'rien en attente'}
            accent={n > 0} onClick={() => aller('/a-traiter')} />
        </div>
      </section>

      {/* ---- grille qui remplit le reste de l'écran */}
      <div className="grid min-h-0 flex-1 gap-6 xl:grid-cols-[minmax(0,1fr)_400px]">
        <div className="flex min-h-0 min-w-0 flex-col gap-6">
          <Carte className="flex min-h-[260px] flex-1 flex-col" titre="Montants encaissés par jour"
            sousTitre="Toutes les tontines · 14 derniers jours (heure de saisie sur le téléphone)"
            action={<span className="rounded-full bg-primaire/10 px-3 py-1 text-xs font-semibold text-primaire tabular-nums">{francs(semaine)} sur 7 jours</span>}>
            <div className="min-h-0 flex-1"><CourbeEncaisse jours={jours} /></div>
          </Carte>
          <Carte className="shrink-0" titre="Tontines" action={
            <div className="flex items-center gap-3">
              <a href="#/tontines" className="inline-flex items-center gap-1 text-sm font-medium text-primaire hover:underline">Toutes <ArrowRight size={14} /></a>
              <Bouton variante="contour" className="h-9" onClick={() => setCreerTontine(true)}><Plus size={15} /> Créer</Bouton>
            </div>}>
            {d.tontines.length === 0 ? (
              <button onClick={() => setCreerTontine(true)} className="w-full rounded-xl border-2 border-dashed border-bordure py-5 text-sm font-medium text-attenue hover:border-primaire/50 hover:text-primaire">
                Créer la première tontine
              </button>
            ) : (
              <ul className="-mx-2 -my-1">{d.tontines.slice(0, 3).map((v) => <LigneTontine key={v.tontine.id} v={v} />)}</ul>
            )}
          </Carte>
        </div>
        <div className="relative min-h-[420px]">
          <Carte className="flex flex-col xl:absolute xl:inset-0" titre={<span className="inline-flex items-center gap-2"><span className="pouls size-2 rounded-full bg-succes" />Fil en direct</span>}
            sousTitre="Événements reçus par MQTT (WebSocket)">
            <div className="defile -mr-3 min-h-0 flex-1 overflow-y-auto pr-3"><FilEnDirect fil={fil} d={d} limite={60} /></div>
          </Carte>
        </div>
      </div>

      <CreerTontine ouverte={creerTontine} fermer={() => setCreerTontine(false)} apres={recharger} />
      {creerCollecteur && (
        <FormCollecteur ouverte fermer={() => setCreerCollecteur(false)} apres={recharger}
          tontines={d.tontines.map((v) => ({ id: v.tontine.id, nom: v.tontine.nom }))} />
      )}
    </div>
  )
}

function Stat({ icone, libelle, valeur, detail, accent, onClick }: {
  icone: ReactNode; libelle: string; valeur: ReactNode; detail: string; accent?: boolean; onClick?: () => void
}) {
  const Balise = onClick ? 'button' : 'div'
  return (
    <Balise onClick={onClick} className={cx('rounded-2xl bg-white/8 px-4 py-3 text-left ring-1 ring-white/10 backdrop-blur-sm transition', onClick && 'hover:bg-white/14', accent && 'ring-or/60')}>
      <div className="flex items-center gap-2 text-sm text-white/70">
        <span className={cx('grid size-7 shrink-0 place-items-center rounded-lg', accent ? 'bg-or/25 text-or' : 'bg-white/12 text-white')}>{icone}</span>
        <span className="truncate">{libelle}</span>
      </div>
      <p className="mt-1.5 text-xl font-bold tracking-tight tabular-nums">{valeur}</p>
      <p className="mt-0.5 truncate text-xs text-white/55">{detail}</p>
    </Balise>
  )
}

// ================================================================ carte d'une tontine
export function CarteTontine({ v }: { v: VueTontine }) {
  const t = v.tontine
  const membres = new Map(t.membres.map((m) => [m.membre, m]))
  const cour = t.tour_courant
  const detail = cour ? v.tours[cour] : undefined
  const payes = detail?.payes.length ?? 0
  const verses = t.tours.filter((x) => x.etat === 'VERSE').length
  const alertes = v.conflits.length + v.signalements.length
  const benef = cour ? t.tours.find((x) => x.numero === cour)?.beneficiaire : undefined
  const bande = t.phase === 'LANCEE' ? 'from-primaire to-nuit-2' : t.phase === 'TERMINEE' ? 'from-succes to-nuit-2' : 'from-attenue to-nuit-2'
  return (
    <button onClick={() => aller(`/tontine/${t.id}`)}
      className="group overflow-hidden rounded-2xl border border-bordure bg-carte text-left transition hover:-translate-y-0.5 hover:border-primaire/40 hover:shadow-lg">
      <div className={cx('relative h-16 bg-gradient-to-r p-4 text-white', bande)}>
        <div className="pointer-events-none absolute -top-6 -right-6 size-24 rounded-full bg-white/10" />
        <p className="relative truncate pr-24 font-semibold">{t.nom}</p>
        <p className="relative text-xs text-white/75">{francs(t.montant)} · {rythme(t.frequence)}</p>
        <span className="absolute top-3.5 right-3 rounded-full bg-white/90 px-2.5 py-0.5 text-xs font-semibold text-nuit">
          {t.phase === 'CREEE' ? 'Inscriptions' : t.phase === 'LANCEE' ? 'En cours' : 'Terminée'}
        </span>
      </div>
      <div className="space-y-4 p-4">
        <div className="flex items-center justify-between">
          <PileAvatars noms={t.membres.map((m) => nomMembre(m))} max={5} taille={28} />
          <span className="text-xs text-attenue">{t.membres.length}/{t.nb_membres} membres</span>
        </div>
        {t.phase === 'CREEE' ? (
          <Barre libelle="Inscriptions" valeur={`${t.membres.length}/${t.nb_membres}`} part={t.membres.length / t.nb_membres} ton="neutre" />
        ) : (
          <>
            {cour && <Barre libelle={`Tour ${cour} : ont payé`} valeur={`${payes}/${t.nb_membres}`} part={payes / t.nb_membres} ton="primaire" />}
            <Barre libelle="Cagnottes versées" valeur={`${verses}/${t.nb_membres}`} part={verses / t.nb_membres} ton="succes" />
          </>
        )}
        <div className="flex items-center justify-between gap-2 border-t border-bordure pt-3 text-sm">
          {benef ? (
            <span className="inline-flex min-w-0 items-center gap-1.5 text-attenue">
              <Trophy size={14} className="shrink-0 text-or" />
              <span className="truncate">Tour {cour} : <b className="text-encre">{nomMembre(membres.get(benef), benef)}</b></span>
            </span>
          ) : <span className="text-attenue">{t.phase === 'CREEE' ? 'Pas encore lancée' : 'Terminée'}</span>}
          {alertes ? <Pastille ton="attente" icone={<AlertTriangle size={12} />}>{alertes}</Pastille>
            : <ArrowRight size={16} className="shrink-0 text-primaire opacity-50 transition group-hover:translate-x-0.5 group-hover:opacity-100" />}
        </div>
      </div>
    </button>
  )
}

function LigneTontine({ v }: { v: VueTontine }) {
  const t = v.tontine
  const cour = t.tour_courant
  const payes = cour ? v.tours[cour]?.payes.length ?? 0 : 0
  const verses = t.tours.filter((x) => x.etat === 'VERSE').length
  const benef = cour ? t.tours.find((x) => x.numero === cour)?.beneficiaire : undefined
  const nomBenef = benef ? nomMembre(t.membres.find((m) => m.membre === benef), benef) : ''
  const alertes = v.conflits.length + v.signalements.length
  return (
    <li>
      <a href={`#/tontine/${t.id}`} className="group grid grid-cols-[minmax(0,1.3fr)_minmax(0,1fr)_minmax(0,1fr)_auto] items-center gap-5 rounded-xl px-2 py-2.5 transition hover:bg-primaire/6">
        <div className="flex min-w-0 items-center gap-3">
          <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-gradient-to-br from-primaire to-nuit-2 text-white"><Wallet size={18} /></span>
          <div className="min-w-0">
            <p className="truncate font-semibold">{t.nom}</p>
            <p className="truncate text-xs text-attenue">{francs(t.montant)} · {t.nb_membres} membres{benef ? <> · <Trophy size={11} className="inline text-or" /> {nomBenef}</> : ''}</p>
          </div>
        </div>
        {t.phase === 'CREEE'
          ? <Barre libelle="Inscriptions" valeur={`${t.membres.length}/${t.nb_membres}`} part={t.membres.length / t.nb_membres} ton="neutre" />
          : <Barre libelle={cour ? `Tour ${cour} payé` : 'Terminée'} valeur={cour ? `${payes}/${t.nb_membres}` : '—'} part={cour ? payes / t.nb_membres : 1} ton="primaire" />}
        <Barre libelle="Versées" valeur={`${verses}/${t.nb_membres}`} part={verses / t.nb_membres} ton="succes" />
        {alertes ? <Pastille ton="attente" icone={<AlertTriangle size={12} />}>{alertes}</Pastille>
          : <ArrowRight size={16} className="text-primaire opacity-40 transition group-hover:translate-x-0.5 group-hover:opacity-100" />}
      </a>
    </li>
  )
}

function Barre({ libelle, valeur, part, ton }: { libelle: string; valeur: string; part: number; ton: 'primaire' | 'succes' | 'neutre' }) {
  return (
    <div>
      <div className="mb-1.5 flex justify-between text-sm"><span className="text-attenue">{libelle}</span><span className="font-semibold tabular-nums">{valeur}</span></div>
      <Progression part={part} ton={ton} />
    </div>
  )
}

function CarteCreer({ onClick }: { onClick: () => void }) {
  return (
    <button onClick={onClick}
      className="group flex min-h-[220px] flex-col items-center justify-center gap-3 rounded-2xl border-2 border-dashed border-bordure text-attenue transition hover:border-primaire/50 hover:bg-primaire/4 hover:text-primaire">
      <span className="grid size-12 place-items-center rounded-full bg-primaire/10 text-primaire transition group-hover:scale-110"><Plus size={22} /></span>
      <span className="font-semibold">Créer une tontine</span>
      <span className="max-w-[220px] text-center text-xs">Montant, nombre de membres, fréquence : les collecteurs inscrivent ensuite les membres.</span>
    </button>
  )
}

// ================================================================ toutes les tontines
export function PageTontines({ d, recharger }: { d: Donnees; recharger: Recharger }) {
  const [creer, setCreer] = useState(false)
  const [filtre, setFiltre] = useState<'toutes' | 'CREEE' | 'LANCEE' | 'TERMINEE'>('toutes')
  const liste = d.tontines.filter((v) => filtre === 'toutes' || v.tontine.phase === filtre)
  const compte = (p: string) => d.tontines.filter((v) => v.tontine.phase === p).length
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center gap-2">
        {([['toutes', `Toutes (${d.tontines.length})`], ['LANCEE', `En cours (${compte('LANCEE')})`], ['CREEE', `Inscriptions (${compte('CREEE')})`], ['TERMINEE', `Terminées (${compte('TERMINEE')})`]] as const).map(([k, l]) => (
          <button key={k} onClick={() => setFiltre(k)}
            className={cx('h-9 rounded-full px-4 text-sm font-medium transition', filtre === k ? 'bg-nuit text-white dark:bg-primaire dark:text-[#06231a]' : 'bg-carte text-attenue ring-1 ring-bordure hover:text-encre')}>
            {l}
          </button>
        ))}
        <span className="flex-1" />
        <Bouton onClick={() => setCreer(true)}><Plus size={16} /> Nouvelle tontine</Bouton>
      </div>
      {liste.length === 0 && filtre !== 'toutes' ? (
        <Carte><Vide icone={<Wallet size={20} />} titre="Aucune tontine dans cette catégorie" /></Carte>
      ) : (
        <div className="grid gap-5 md:grid-cols-2 2xl:grid-cols-3">
          {liste.map((v) => <CarteTontine key={v.tontine.id} v={v} />)}
          {filtre === 'toutes' && <CarteCreer onClick={() => setCreer(true)} />}
        </div>
      )}
      <CreerTontine ouverte={creer} fermer={() => setCreer(false)} apres={recharger} />
    </div>
  )
}
