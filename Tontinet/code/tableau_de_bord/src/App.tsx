// Tableau de bord de l'organisatrice : connexion, puis coquille (menu, en-tête
// avec l'état de la grappe et du flux temps réel) et pages.
import {
  AlertTriangle, ChevronRight, LayoutDashboard, Loader2, LockKeyhole, LogOut, Moon, Plus, RefreshCw, Server, ShieldCheck, Sun,
  Users, Wallet, Wallet2,
} from 'lucide-react'
import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { Annonces, useAnnoncer } from './annonces'
import { connecter, deconnecter, jeton, quandSessionExpire } from './api'
import { REPLIQUES, useDonnees, type Donnees } from './donnees'
import { PageTontines, VueEnsemble } from './ensemble'
import { FicheMembre, PageCollecteur } from './fiches'
import { CreerTontine, Trancher } from './formulaires'
import { IllustrationTontine } from './illustration'
import { PageATraiter, PageCollecteurs, PageTontine, aTraiter, decrire } from './pages'
import { useTempsReel, type EtatFlux } from './tempsReel'
import type { Evenement, FicheEnConflit } from './types'
import { Bouton, cx, styleSaisie } from './ui'

export default function App() {
  const [connecte, setConnecte] = useState(() => !!jeton())
  useEffect(() => quandSessionExpire(() => setConnecte(false)), [])
  return (
    <Annonces>
      {connecte ? <Tableau quitter={() => { deconnecter(); setConnecte(false) }} /> : <Connexion entrer={() => setConnecte(true)} />}
    </Annonces>
  )
}

// ------------------------------------------------------------ connexion
function Logo({ grand }: { grand?: boolean }) {
  return (
    <span className={cx('grid place-items-center rounded-xl bg-gradient-to-br from-or to-[#b9822a] text-white shadow-md', grand ? 'size-14' : 'size-10')}>
      <Wallet2 size={grand ? 28 : 20} strokeWidth={2.2} />
    </span>
  )
}

function Connexion({ entrer }: { entrer: () => void }) {
  const [mdp, setMdp] = useState('')
  const [erreur, setErreur] = useState<string | null>(null)
  const [occupe, setOccupe] = useState(false)
  const valider = async (e: FormEvent) => {
    e.preventDefault()
    setOccupe(true)
    setErreur(null)
    try {
      await connecter(mdp)
      entrer()
    } catch (x) {
      setErreur((x as Error).message)
    } finally {
      setOccupe(false)
    }
  }
  return (
    <main className="grid min-h-screen lg:grid-cols-[1.15fr_1fr]">
      <section className="relative hidden overflow-hidden bg-gradient-to-br from-nuit via-nuit-2 to-primaire dark:to-[#2d4a6a] p-12 text-white lg:flex lg:flex-col">
        <div className="pointer-events-none absolute -top-32 -left-24 size-[28rem] rounded-full bg-white/5" />
        <div className="pointer-events-none absolute -right-20 -bottom-40 size-[30rem] rounded-full bg-or/10" />
        <div className="relative flex items-center gap-3 text-lg font-semibold"><Logo /> TontiNet</div>
        <div className="relative flex flex-1 items-center justify-center py-8"><IllustrationTontine /></div>
        <div className="relative max-w-lg">
          <h1 className="text-3xl leading-tight font-bold xl:text-4xl">Chaque cotisation compte.<br />Suivez-les toutes, en direct.</h1>
          <p className="mt-3 text-white/75">La collecte de chaque tour, vos collecteurs, les cagnottes versées et ce qui demande votre attention, sur un seul écran.</p>
        </div>
      </section>
      <section className="flex items-center justify-center p-6">
        <form onSubmit={valider} className="w-full max-w-sm">
          <div className="mb-10"><Logo grand /></div>
          <p className="text-sm font-semibold tracking-wider text-primaire uppercase">Espace organisatrice</p>
          <h2 className="mt-1 text-3xl font-bold tracking-tight">Bon retour 👋</h2>
          <p className="mt-2 text-attenue">Entrez votre mot de passe pour ouvrir le tableau de bord.</p>
          <label className="mt-8 block">
            <span className="mb-1.5 block text-sm font-medium">Mot de passe</span>
            <div className="relative">
              <input type="password" className={cx(styleSaisie, 'h-12 bg-carte pr-11')} value={mdp} onChange={(e) => setMdp(e.target.value)} autoFocus required />
              <LockKeyhole size={18} className="pointer-events-none absolute top-1/2 right-3.5 -translate-y-1/2 text-attenue" />
            </div>
          </label>
          {erreur && <p className="mt-3 rounded-xl bg-alerte/10 px-3 py-2 text-sm text-alerte">{erreur}</p>}
          <Bouton className="mt-6 h-12 w-full text-base" disabled={occupe || !mdp}>
            {occupe ? <Loader2 size={18} className="animate-spin" /> : 'Se connecter'}
          </Bouton>
          <div className="mt-8 flex items-start gap-3 rounded-2xl border border-bordure bg-carte p-4 text-sm text-attenue">
            <ShieldCheck size={18} className="mt-0.5 shrink-0 text-succes" />
            <p>Connexion chiffrée (TLS). Session de 8 heures, propre à cet onglet. Les numéros des membres restent masqués.</p>
          </div>
        </form>
      </section>
    </main>
  )
}

// ------------------------------------------------------------ routage (#/…)
function useRoute() {
  const lire = () => location.hash.replace(/^#/, '') || '/'
  const [route, setRoute] = useState(lire)
  useEffect(() => {
    const f = () => setRoute(lire())
    addEventListener('hashchange', f)
    return () => removeEventListener('hashchange', f)
  }, [])
  return route
}

function useTheme() {
  const [sombre, setSombre] = useState(() => document.documentElement.classList.contains('dark'))
  const basculer = () => {
    const s = !sombre
    document.documentElement.classList.toggle('dark', s)
    localStorage.setItem('theme', s ? 'sombre' : 'clair')
    setSombre(s)
  }
  return { sombre, basculer }
}

// ------------------------------------------------------------ coquille
function Tableau({ quitter }: { quitter: () => void }) {
  const d = useDonnees()
  const route = useRoute()
  const annoncer = useAnnoncer()
  const { sombre, basculer } = useTheme()
  const { recharger } = d
  const [creer, setCreer] = useState(false)
  const [fiche, setFiche] = useState<{ tontine: string; membre: string } | null>(null)
  const [conflit, setConflit] = useState<{ tontine: string; f: FicheEnConflit } | null>(null)

  // Un événement reçu : on recharge (peu après, pour regrouper une rafale) et on l'annonce.
  const [aRecharger, setARecharger] = useState(0)
  const [dernier, setDernier] = useState<Evenement | null>(null)
  const surEvenement = useCallback((e: Evenement) => {
    setDernier(e)
    setARecharger((n) => n + 1)
  }, [])
  const { etat, fil } = useTempsReel(surEvenement)
  useEffect(() => {
    if (!aRecharger) return
    const m = setTimeout(() => void recharger(), 400)
    return () => clearTimeout(m)
  }, [aRecharger, recharger])
  useEffect(() => {
    if (!dernier) return
    const x = decrire(dernier, d)
    annoncer('direct', x.titre, x.texte)
  }, [dernier])

  const idTontine = route.startsWith('/tontine/') ? decodeURIComponent(route.slice(9)) : null
  const idCollecteur = route.startsWith('/collecteur/') ? decodeURIComponent(route.slice(12)) : null
  const vue = idTontine ? d.tontines.find((v) => v.tontine.id === idTontine) : undefined
  const vueFiche = fiche ? d.tontines.find((v) => v.tontine.id === fiche.tontine) : undefined
  const n = aTraiter(d)

  let titre = 'Vue d’ensemble'
  let parent: [string, string] | null = null
  let contenu: ReactNode = <VueEnsemble d={d} fil={fil} recharger={recharger} />
  if (route === '/tontines') {
    titre = 'Tontines'
    contenu = <PageTontines d={d} recharger={recharger} />
  } else if (route === '/collecteurs') {
    titre = 'Collecteurs'
    contenu = <PageCollecteurs d={d} recharger={recharger} />
  } else if (idCollecteur) {
    titre = d.collecteurs.find((c) => c.id === idCollecteur)?.nom ?? idCollecteur
    parent = ['Collecteurs', '/collecteurs']
    contenu = <PageCollecteur d={d} id={idCollecteur} recharger={recharger} ouvrirMembre={(tontine, membre) => setFiche({ tontine, membre })} />
  } else if (route === '/a-traiter') {
    titre = 'À traiter'
    contenu = <PageATraiter d={d} recharger={recharger} />
  } else if (idTontine) {
    titre = vue?.tontine.nom ?? idTontine
    parent = ['Tontines', '/tontines']
    contenu = vue ? <PageTontine v={vue} d={d} recharger={recharger} ouvrirMembre={(membre) => setFiche({ tontine: vue.tontine.id, membre })} />
      : <p className="text-attenue">{d.charge ? 'Chargement…' : 'Tontine introuvable.'}</p>
  }

  return (
    <div className="flex h-screen overflow-hidden">
      <aside className="hidden w-[264px] shrink-0 flex-col bg-nuit p-4 text-white md:flex">
        <div className="mb-7 flex items-center gap-3 px-2 pt-1">
          <Logo />
          <div><p className="text-[15px] font-bold leading-tight">TontiNet</p><p className="text-xs text-white/55">Espace organisatrice</p></div>
        </div>
        <button onClick={() => setCreer(true)}
          className="mb-6 flex h-10 items-center justify-center gap-2 rounded-xl bg-white/10 text-sm font-semibold ring-1 ring-white/15 transition hover:bg-white/16">
          <Plus size={16} /> Nouvelle tontine
        </button>
        <nav className="space-y-1">
          <Lien actif={route === '/'} href="/" icone={<LayoutDashboard size={18} />}>Vue d’ensemble</Lien>
          <Lien actif={route === '/tontines' || !!idTontine} href="/tontines" icone={<Wallet size={18} />}>Tontines</Lien>
          <Lien actif={route === '/collecteurs' || !!idCollecteur} href="/collecteurs" icone={<Users size={18} />}>Collecteurs</Lien>
          <Lien actif={route === '/a-traiter'} href="/a-traiter" icone={<AlertTriangle size={18} />} badge={n}>À traiter</Lien>
        </nav>
        <p className="mt-7 mb-2 px-3 text-[11px] font-semibold tracking-wider text-white/40 uppercase">Mes tontines</p>
        <nav className="defile min-h-0 flex-1 space-y-1 overflow-y-auto">
          {d.tontines.map((v) => (
            <Lien key={v.tontine.id} actif={idTontine === v.tontine.id} href={`/tontine/${v.tontine.id}`}
              icone={<span className={cx('size-2 rounded-full', v.tontine.phase === 'LANCEE' ? 'bg-[#8ab0dc]' : v.tontine.phase === 'TERMINEE' ? 'bg-[#6fcb95]' : 'bg-white/40')} />}>
              {v.tontine.nom}
            </Lien>
          ))}
        </nav>
        <Grappe d={d} />
        <button onClick={quitter} className="mt-3 flex items-center gap-3 rounded-xl px-3 py-2 text-sm text-white/60 transition hover:bg-white/8 hover:text-white">
          <LogOut size={18} /> Se déconnecter
        </button>
      </aside>

      <main className="flex min-w-0 flex-1 flex-col">
        <header className="z-30 flex shrink-0 items-center gap-3 border-b border-bordure bg-carte/80 px-6 py-4 backdrop-blur md:px-8">
          <div className="min-w-0 flex-1">
            {parent && <p className="flex items-center gap-1 text-xs text-attenue"><a href={`#${parent[1]}`} className="hover:text-encre">{parent[0]}</a><ChevronRight size={12} /></p>}
            <h1 className="truncate text-xl font-bold tracking-tight">{titre}</h1>
          </div>
          <Flux etat={etat} />
          <span className="hidden text-xs text-attenue tabular-nums lg:inline">
            {d.majLe ? `à jour à ${d.majLe.toLocaleTimeString('fr-FR')}` : ''}
          </span>
          <Bouton variante="discret" carre onClick={() => void recharger()} title="Actualiser" aria-label="Actualiser"><RefreshCw size={18} /></Bouton>
          <Bouton variante="discret" carre onClick={basculer} title={sombre ? 'Thème clair' : 'Thème sombre'} aria-label="Changer de thème">
            {sombre ? <Sun size={18} /> : <Moon size={18} />}
          </Bouton>
        </header>
        <div key={route} className="defile min-h-0 flex-1 overflow-y-auto">
          <div className="mx-auto flex min-h-full max-w-[1600px] flex-col p-6 md:p-8">
            {d.erreur && (
              <p className="mb-6 flex items-center gap-2 rounded-xl border border-alerte/30 bg-alerte/8 px-4 py-3 text-sm text-alerte">
                <AlertTriangle size={16} /> {d.erreur} Les chiffres affichés peuvent dater de la dernière mise à jour.
              </p>
            )}
            {contenu}
          </div>
        </div>
      </main>

      <CreerTontine ouverte={creer} fermer={() => setCreer(false)} apres={recharger} />
      {fiche && vueFiche && (
        <FicheMembre v={vueFiche} membre={fiche.membre} d={d} fermer={() => setFiche(null)}
          trancher={(f) => { setConflit({ tontine: vueFiche.tontine.id, f }); setFiche(null) }} />
      )}
      {conflit && <Trancher tontine={conflit.tontine} fiche={conflit.f} ouverte fermer={() => setConflit(null)} apres={recharger} />}
    </div>
  )
}

function Lien({ href, actif, icone, badge, children }: { href: string; actif: boolean; icone: ReactNode; badge?: number; children: ReactNode }) {
  return (
    <a href={`#${href}`} className={cx('relative flex items-center gap-3 rounded-xl px-3 py-2 text-sm font-medium transition',
      actif ? 'bg-white/12 text-white' : 'text-white/65 hover:bg-white/6 hover:text-white')}>
      {actif && <span className="absolute top-2 bottom-2 left-0 w-1 rounded-r-full bg-or" />}
      <span className="grid size-5 place-items-center">{icone}</span>
      <span className="min-w-0 flex-1 truncate">{children}</span>
      {!!badge && <span className="rounded-full bg-or px-2 py-0.5 text-xs font-bold text-nuit">{badge}</span>}
    </a>
  )
}

function Flux({ etat }: { etat: EtatFlux }) {
  const t = { direct: ['En direct', 'text-succes bg-succes/12', 'bg-succes'], connexion: ['Connexion…', 'text-attenue bg-attenue/12', 'bg-attenue'], coupe: ['Flux coupé', 'text-attente bg-attente/14', 'bg-attente'] }[etat]
  return (
    <span className={cx('inline-flex items-center gap-2 rounded-full px-3 py-1 text-xs font-semibold', t[1])}
      title="Notifications reçues par MQTT sur WebSocket (wss://…/mqtt)">
      <span className={cx('size-2 rounded-full', t[2], etat === 'direct' && 'pouls')} />
      {t[0]}
    </span>
  )
}

/** État des trois répliques (rôle Raft, terme), en bas du menu. */
function Grappe({ d }: { d: Donnees }) {
  const enLigne = REPLIQUES.filter((r) => d.grappe[r]).length
  return (
    <div className="mt-4 rounded-xl bg-white/6 p-3 ring-1 ring-white/10">
      <p className="mb-2 flex items-center gap-2 text-xs font-semibold text-white/60">
        <Server size={14} /> Grappe · {enLigne}/3 en ligne
      </p>
      <div className="space-y-1.5">
        {REPLIQUES.map((r) => {
          const e = d.grappe[r]
          return (
            <div key={r} className="flex items-center gap-2 text-sm">
              <span className={cx('size-2 rounded-full', !e ? 'bg-[#ec8278]' : e.role === 'LEADER' ? 'bg-[#6fcb95]' : 'bg-[#8ab0dc]')} />
              <span className="font-mono text-xs font-semibold">{r}</span>
              <span className="flex-1 text-xs text-white/55">{!e ? 'injoignable' : e.role === 'LEADER' ? 'leader' : e.role === 'CANDIDAT' ? 'candidat' : 'suiveur'}</span>
              {e && <span className="text-xs text-white/45 tabular-nums">terme {e.terme}</span>}
            </div>
          )
        })}
      </div>
    </div>
  )
}
