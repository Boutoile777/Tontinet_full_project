// Fiche d'un membre (panneau latéral) et page d'un collecteur.
import {
  ArrowLeft, Banknote, BriefcaseBusiness, Cake, CheckCircle2, Clock, Coins, FileSignature, FileWarning, Fingerprint,
  KeyRound, MapPin, Phone, Receipt, Star, Trophy, UserCog, Users, X,
} from 'lucide-react'
import { useEffect, useState, type ReactNode } from 'react'
import { lire } from './api'
import { activite, comptees, francs, nomMembre } from './calculs'
import type { Donnees } from './donnees'
import { FormCollecteur, Reinitialiser } from './formulaires'
import { ActiviteJours } from './graphiques'
import type { Collecteur, Cotisation, FicheEnConflit, Membre, VueTontine } from './types'
import { Avatar, Bouton, Carte, Pastille, Tiroir, Vide, cx } from './ui'

const nomCollecteur = (d: Donnees, id: string) => d.collecteurs.find((c) => c.id === id)?.nom ?? id
export const codeRecu = (id: string) => {
  const h = id.replace(/-/g, '').toUpperCase()
  return h.length < 8 ? h : `${h.slice(0, 4)}-${h.slice(4, 8)}`
}
const dateHeure = (iso: string) => {
  const d = new Date(iso)
  return Number.isNaN(d.getTime()) ? '—'
    : d.toLocaleDateString('fr-FR', { day: 'numeric', month: 'short' }) + ' à ' + d.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })
}

interface Engagement { membre: string; reglement_version: string; signature_png: string; collecteur: string; signe_le: string }

function Ligne({ icone, libelle, children }: { icone: ReactNode; libelle: string; children: ReactNode }) {
  return (
    <div className="flex items-center gap-3 py-2.5">
      <span className="grid size-8 shrink-0 place-items-center rounded-lg bg-primaire/10 text-primaire">{icone}</span>
      <span className="w-24 shrink-0 text-sm text-attenue">{libelle}</span>
      <span className="min-w-0 flex-1 truncate text-sm font-medium">{children}</span>
    </div>
  )
}

function Section({ titre, children }: { titre: string; children: ReactNode }) {
  return (
    <section className="rounded-2xl border border-bordure bg-carte p-4">
      <h3 className="mb-2 text-xs font-semibold tracking-wider text-attenue uppercase">{titre}</h3>
      {children}
    </section>
  )
}

// ================================================================ fiche d'un membre
export function FicheMembre({ v, membre, d, fermer, trancher }: {
  v: VueTontine; membre: string | null; d: Donnees; fermer: () => void; trancher: (f: FicheEnConflit) => void
}) {
  const [engagement, setEngagement] = useState<Engagement | null | undefined>(undefined)
  const t = v.tontine
  useEffect(() => {
    if (!membre) return
    setEngagement(undefined)
    void lire<{ engagements: Engagement[] }>(`/tontines/${t.id}/engagements`, { engagements: [] })
      .then((r) => setEngagement(r.engagements.find((e) => e.membre === membre) ?? null))
  }, [t.id, membre])
  const m = t.membres.find((x) => x.membre === membre)
  if (!membre || !m) return <Tiroir ouvert={false} fermer={fermer}>{null}</Tiroir>

  const siennes = comptees(v.cotisations).filter((c) => c.membre === membre).sort((a, b) => a.tour - b.tour)
  const payesTours = new Set(siennes.map((c) => c.tour))
  const rang = t.ordre.indexOf(membre) + 1
  const cour = t.tour_courant
  const ouverts = t.phase === 'CREEE' ? 0 : cour ?? t.nb_membres
  const sonTour = rang ? t.tours.find((x) => x.numero === rang) : undefined
  const conflit = v.conflits.find((f) => f.membre === membre)

  return (
    <Tiroir ouvert fermer={fermer} largeur={500}>
      <header className="relative overflow-hidden bg-gradient-to-br from-nuit to-primaire dark:to-[#0e5a43] px-6 pt-8 pb-16 text-white">
        <div className="pointer-events-none absolute -top-10 -right-10 size-40 rounded-full bg-white/8" />
        <p className="text-xs tracking-wider text-white/60 uppercase">Fiche membre · {t.nom}</p>
      </header>
      <div className="-mt-12 space-y-4 px-5 pb-8">
        <div className="relative rounded-2xl border border-bordure bg-carte p-5 shadow-sm">
          <div className="flex items-center gap-4">
            <span className="rounded-full ring-4 ring-carte"><Avatar nom={nomMembre(m)} taille={64} accent /></span>
            <div className="min-w-0">
              <h2 className="truncate text-xl font-bold">{nomMembre(m)}</h2>
              <p className="text-sm text-attenue">Identifiant : {m.membre}</p>
            </div>
          </div>
          <div className="mt-4 flex flex-wrap gap-1.5">
            {rang > 0 && (sonTour?.etat === 'VERSE' ? <Pastille ton="succes" icone={<Banknote size={12} />}>Cagnotte reçue au tour {rang}</Pastille>
              : rang === cour ? <Pastille ton="attente" icone={<Trophy size={12} />}>Bénéficiaire du tour en cours</Pastille>
                : <Pastille ton="primaire" icone={<Star size={12} />}>Bénéficiaire du tour {rang}</Pastille>)}
            {engagement ? <Pastille ton="succes" icone={<FileSignature size={12} />}>Règlement signé</Pastille>
              : engagement === null && <Pastille ton="neutre" icone={<FileSignature size={12} />}>Règlement non signé</Pastille>}
            {m.en_conflit && <Pastille ton="alerte" icone={<FileWarning size={12} />}>Fiche en conflit</Pastille>}
          </div>
          <div className="mt-4 grid grid-cols-3 gap-2 rounded-xl bg-fond p-3 text-center">
            <div><p className="text-lg font-bold tabular-nums">{francs(siennes.reduce((s, c) => s + c.montant, 0))}</p><p className="text-xs text-attenue">cotisé</p></div>
            <div><p className="text-lg font-bold tabular-nums">{siennes.length}/{ouverts}</p><p className="text-xs text-attenue">tours payés</p></div>
            <div><p className="text-lg font-bold tabular-nums">{rang ? `T${rang}` : '—'}</p><p className="text-xs text-attenue">son tour</p></div>
          </div>
        </div>

        {conflit && (
          <div className="flex items-center gap-3 rounded-2xl border border-alerte/30 bg-alerte/8 p-4">
            <FileWarning className="shrink-0 text-alerte" size={20} />
            <p className="flex-1 text-sm">Deux collecteurs ont modifié cette fiche sans se voir. Choisissez la bonne version.</p>
            <Bouton variante="danger" onClick={() => trancher(conflit)}>Trancher</Bouton>
          </div>
        )}

        {t.phase !== 'CREEE' && (
          <Section titre="Ses cotisations, tour par tour">
            <div className="grid grid-cols-5 gap-2 pt-1">
              {t.tours.map((x) => {
                const paye = payesTours.has(x.numero)
                const passe = cour === null || x.numero < (cour ?? 0)
                const enCours = x.numero === cour
                const ton = paye ? 'border-succes/40 bg-succes/12 text-succes' : enCours ? 'border-attente/40 bg-attente/12 text-attente'
                  : passe ? 'border-alerte/40 bg-alerte/10 text-alerte' : 'border-bordure text-attenue'
                return (
                  <div key={x.numero} title={paye ? 'Payé' : enCours ? 'À payer (tour en cours)' : passe ? 'Non payé' : 'À venir'}
                    className={cx('relative flex flex-col items-center rounded-xl border py-2 text-xs font-semibold', ton)}>
                    {x.numero === rang && <Star size={11} className="absolute top-1 right-1 fill-current text-or" />}
                    <span className="text-[11px] opacity-75">T{x.numero}</span>
                    {paye ? <CheckCircle2 size={16} /> : enCours ? <Clock size={16} /> : passe ? <X size={16} /> : <span className="h-4">·</span>}
                  </div>
                )
              })}
            </div>
            <p className="mt-3 flex flex-wrap gap-x-4 gap-y-1 text-xs text-attenue">
              <span className="inline-flex items-center gap-1"><CheckCircle2 size={12} className="text-succes" /> payé</span>
              <span className="inline-flex items-center gap-1"><Clock size={12} className="text-attente" /> tour en cours</span>
              <span className="inline-flex items-center gap-1"><X size={12} className="text-alerte" /> manquant</span>
              <span className="inline-flex items-center gap-1"><Star size={12} className="text-or" /> son tour</span>
            </p>
          </Section>
        )}

        <Section titre="Identité (numéros masqués, RG7)">
          <div className="divide-y divide-bordure">
            <Ligne icone={<Phone size={15} />} libelle="Téléphone"><span className="font-mono">{m.telephone}</span></Ligne>
            <Ligne icone={<Fingerprint size={15} />} libelle="NPI"><span className="font-mono">{m.npi || '—'}</span></Ligne>
            <Ligne icone={<Cake size={15} />} libelle="Âge">{m.age ? `${m.age} ans` : '—'}</Ligne>
            <Ligne icone={<MapPin size={15} />} libelle="Quartier">{m.quartier || '—'}</Ligne>
            <Ligne icone={<BriefcaseBusiness size={15} />} libelle="Profession">{m.profession || '—'}</Ligne>
            <Ligne icone={<UserCog size={15} />} libelle="Collecteur">
              {m.collecteur ? <a className="text-primaire hover:underline" href={`#/collecteur/${encodeURIComponent(m.collecteur)}`} onClick={fermer}>{nomCollecteur(d, m.collecteur)}</a> : '—'}
            </Ligne>
          </div>
        </Section>

        <Section titre="Règlement de la tontine">
          {engagement === undefined ? <p className="py-2 text-sm text-attenue">Chargement…</p>
            : engagement ? (
              <div className="space-y-3 pt-1">
                <p className="text-sm">Signé le <b>{dateHeure(engagement.signe_le)}</b> devant {nomCollecteur(d, engagement.collecteur)} · version {engagement.reglement_version}</p>
                <div className="rounded-xl border border-bordure bg-white p-3">
                  <img src={`data:image/png;base64,${engagement.signature_png}`} alt={`Signature de ${nomMembre(m)}`} className="mx-auto max-h-28" />
                </div>
              </div>
            ) : <p className="py-2 text-sm text-attenue">Pas encore signé : le collecteur le fait signer sur son téléphone à l’inscription.</p>}
        </Section>

        <Section titre={`Reçus (${siennes.length})`}>
          {siennes.length === 0 ? <p className="py-2 text-sm text-attenue">Aucune cotisation enregistrée.</p> : (
            <ul className="divide-y divide-bordure">
              {siennes.map((c) => (
                <li key={c.id} className="flex items-center gap-3 py-2.5">
                  <span className="grid size-8 place-items-center rounded-lg bg-succes/12 text-succes"><Receipt size={15} /></span>
                  <div className="min-w-0 flex-1">
                    <p className="text-sm font-medium">Tour {c.tour} · {francs(c.montant)}</p>
                    <p className="truncate text-xs text-attenue">{dateHeure(c.cree_le)} · {nomCollecteur(d, c.collecteur)}</p>
                  </div>
                  <span className="font-mono text-xs font-semibold text-attenue">{codeRecu(c.id)}</span>
                </li>
              ))}
            </ul>
          )}
        </Section>
      </div>
    </Tiroir>
  )
}

// ================================================================ page d'un collecteur
export function PageCollecteur({ d, id, recharger, ouvrirMembre }: {
  d: Donnees; id: string; recharger: () => void; ouvrirMembre: (tontine: string, membre: string) => void
}) {
  const [modifier, setModifier] = useState(false)
  const [reinit, setReinit] = useState(false)
  const c: Collecteur | undefined = d.collecteurs.find((x) => x.id === id)
  if (!c) return <Carte><Vide icone={<Users size={20} />} titre={d.charge ? 'Chargement…' : 'Collecteur introuvable'} /></Carte>

  const siennes: (Cotisation & { nomTontine: string; membreNom: string })[] = d.tontines.flatMap((v) => {
    const noms = new Map(v.tontine.membres.map((m) => [m.membre, nomMembre(m)]))
    return comptees(v.cotisations).filter((x) => x.collecteur === id)
      .map((x) => ({ ...x, nomTontine: v.tontine.nom, membreNom: noms.get(x.membre) ?? x.membre }))
  }).sort((a, b) => (b.cree_le ?? '').localeCompare(a.cree_le ?? ''))
  const suivis: { v: VueTontine; m: Membre }[] = d.tontines.flatMap((v) => v.tontine.membres.filter((m) => m.collecteur === id).map((m) => ({ v, m })))
  const total = siennes.reduce((s, x) => s + x.montant, 0)
  const derniere = siennes[0]?.cree_le

  return (
    <div className="space-y-6">
      <a href="#/collecteurs" className="inline-flex items-center gap-1.5 text-sm text-attenue hover:text-encre"><ArrowLeft size={15} /> Tous les collecteurs</a>
      <section className="relative overflow-hidden rounded-3xl bg-gradient-to-br from-nuit via-nuit-2 to-primaire dark:to-[#0e5a43] p-6 text-white">
        <div className="pointer-events-none absolute -top-16 -right-8 size-60 rounded-full bg-white/6" />
        <div className="relative flex flex-wrap items-center gap-5">
          <span className="rounded-full ring-4 ring-white/15"><Avatar nom={c.nom} taille={72} accent /></span>
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-2">
              <h2 className="text-2xl font-bold">{c.nom}</h2>
              {c.demande_reinit ? <Pastille ton="attente" icone={<KeyRound size={12} />}>Mot de passe oublié</Pastille>
                : c.provisoire ? <Pastille ton="neutre" icone={<KeyRound size={12} />}>Mot de passe provisoire</Pastille>
                  : <span className="inline-flex items-center gap-1.5 rounded-full bg-white/15 px-2.5 py-0.5 text-xs font-semibold"><CheckCircle2 size={12} /> Actif</span>}
            </div>
            <p className="text-white/70">{c.id}</p>
          </div>
          <div className="flex gap-2">
            <button onClick={() => setModifier(true)} className="inline-flex h-10 items-center gap-2 rounded-xl bg-white px-4 text-sm font-semibold text-nuit hover:bg-white/90"><UserCog size={16} /> Modifier</button>
            <button onClick={() => setReinit(true)} className="inline-flex h-10 items-center gap-2 rounded-xl bg-white/12 px-4 text-sm font-semibold ring-1 ring-white/20 hover:bg-white/20"><KeyRound size={16} /> Mot de passe</button>
          </div>
        </div>
        <div className="relative mt-6 grid grid-cols-2 gap-3 md:grid-cols-4">
          {[
            [<Coins size={16} key="a" />, 'Encaissé', francs(total)],
            [<Receipt size={16} key="b" />, 'Cotisations', siennes.length],
            [<Users size={16} key="c" />, 'Membres suivis', suivis.length],
            [<Clock size={16} key="d" />, 'Dernière saisie', derniere ? dateHeure(derniere) : '—'],
          ].map(([i, l, val]) => (
            <div key={String(l)} className="rounded-2xl bg-white/8 p-4 ring-1 ring-white/10">
              <p className="flex items-center gap-2 text-sm text-white/70">{i}{l}</p>
              <p className="mt-1.5 truncate text-xl font-bold tabular-nums">{val}</p>
            </div>
          ))}
        </div>
      </section>

      <div className="grid items-start gap-6 xl:grid-cols-[minmax(0,1fr)_380px]">
        <Carte titre="Cotisations saisies par jour" sousTitre="14 derniers jours">
          <ActiviteJours jours={activite(siennes)} />
        </Carte>
        <Carte titre="Tontines confiées" sousTitre="Il ne peut saisir que pour celles-ci">
          {c.tontines.length === 0 ? <p className="text-sm text-attenue">Aucune.</p> : (
            <ul className="space-y-3">
              {c.tontines.map((tid) => {
                const v = d.tontines.find((x) => x.tontine.id === tid)
                const part = siennes.filter((x) => x.tontine === tid).reduce((s, x) => s + x.montant, 0)
                const tout = v ? comptees(v.cotisations).reduce((s, x) => s + x.montant, 0) : 0
                return (
                  <li key={tid}>
                    <a href={`#/tontine/${tid}`} className="block rounded-xl border border-bordure p-3 transition hover:border-primaire/40">
                      <div className="flex justify-between text-sm"><span className="font-medium">{v?.tontine.nom ?? tid}</span><span className="tabular-nums">{francs(part)}</span></div>
                      <div className="mt-2 h-1.5 overflow-hidden rounded-full bg-bordure">
                        <div className="h-full rounded-full bg-primaire" style={{ width: `${tout ? (100 * part) / tout : 0}%` }} />
                      </div>
                      <p className="mt-1 text-xs text-attenue">{tout ? Math.round((100 * part) / tout) : 0} % de ce qui a été encaissé dans cette tontine</p>
                    </a>
                  </li>
                )
              })}
            </ul>
          )}
        </Carte>
      </div>

      <div className="grid items-start gap-6 xl:grid-cols-2">
        <Carte titre={`Membres suivis (${suivis.length})`} sousTitre="Cliquez sur un membre pour ouvrir sa fiche">
          {suivis.length === 0 ? <p className="text-sm text-attenue">Aucun membre inscrit par ce collecteur.</p> : (
            <ul className="defile -mx-2 max-h-[420px] overflow-y-auto">
              {suivis.map(({ v, m }) => {
                const cour = v.tontine.tour_courant
                const paye = cour ? v.tours[cour]?.payes.includes(m.membre) : false
                return (
                  <li key={`${v.tontine.id}/${m.membre}`}>
                    <button onClick={() => ouvrirMembre(v.tontine.id, m.membre)} className="flex w-full items-center gap-3 rounded-xl px-2 py-2 text-left transition hover:bg-primaire/6">
                      <Avatar nom={nomMembre(m)} taille={34} />
                      <div className="min-w-0 flex-1">
                        <p className="truncate text-sm font-medium">{nomMembre(m)}</p>
                        <p className="truncate text-xs text-attenue">{v.tontine.nom} · {m.telephone}</p>
                      </div>
                      {cour && (paye ? <Pastille ton="succes" icone={<CheckCircle2 size={12} />}>Tour {cour} payé</Pastille>
                        : <Pastille ton="neutre" icone={<Clock size={12} />}>Tour {cour}</Pastille>)}
                    </button>
                  </li>
                )
              })}
            </ul>
          )}
        </Carte>
        <Carte titre="Dernières saisies">
          {siennes.length === 0 ? <p className="text-sm text-attenue">Aucune cotisation saisie.</p> : (
            <ul className="divide-y divide-bordure">
              {siennes.slice(0, 8).map((x) => (
                <li key={x.id} className="flex items-center gap-3 py-2.5">
                  <span className="grid size-8 place-items-center rounded-lg bg-succes/12 text-succes"><Receipt size={15} /></span>
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-sm font-medium">{x.membreNom} · {francs(x.montant)}</p>
                    <p className="truncate text-xs text-attenue">Tour {x.tour} · {x.nomTontine} · {dateHeure(x.cree_le)}</p>
                  </div>
                  <span className="font-mono text-xs font-semibold text-attenue">{codeRecu(x.id)}</span>
                </li>
              ))}
            </ul>
          )}
        </Carte>
      </div>

      {modifier && <FormCollecteur key={c.id} existant={c} ouverte fermer={() => setModifier(false)} apres={recharger}
        tontines={d.tontines.map((v) => ({ id: v.tontine.id, nom: v.tontine.nom }))} />}
      {reinit && <Reinitialiser c={c} ouverte fermer={() => setReinit(false)} apres={recharger} />}
    </div>
  )
}
