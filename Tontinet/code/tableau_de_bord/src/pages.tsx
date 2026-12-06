// Pages du tableau de bord.
import {
  Banknote, CheckCircle2, CircleDashed, Clock, Coins, FileWarning, KeyRound,
  Eye, Megaphone, PencilLine, Plus, Receipt, Rocket, Trophy, UserCog, Users,
} from 'lucide-react'
import { useState } from 'react'
import { activite, francs, nomMembre, parCollecteur, pourcent, soldesParTour, rythme } from './calculs'
import type { Donnees } from './donnees'
import { FormCollecteur, LancerTontine, Reinitialiser, Trancher } from './formulaires'
import { ActiviteJours, Anneau, CollecteParTour, EncaisseParCollecteur, type PointTour } from './graphiques'
import type { Collecteur, Evenement, FicheEnConflit, VueTontine } from './types'
import { Avatar, Bouton, Carte, Pastille, Vide, cx } from './ui'

type Recharger = () => void
const aller = (chemin: string) => { location.hash = chemin }

const phase = (p: string) =>
  p === 'CREEE' ? <Pastille ton="neutre" icone={<CircleDashed size={12} />}>Inscriptions</Pastille>
    : p === 'LANCEE' ? <Pastille ton="primaire" icone={<Rocket size={12} />}>En cours</Pastille>
      : <Pastille ton="succes" icone={<CheckCircle2 size={12} />}>Terminée</Pastille>

/** Nombre de choses à traiter par l'organisatrice (conflits, signalements, mots de passe oubliés). */
export function aTraiter(d: Donnees) {
  return d.tontines.reduce((n, v) => n + v.conflits.length + v.signalements.length, 0)
    + d.collecteurs.filter((c) => c.demande_reinit).length
}

const nomCollecteur = (d: Donnees, id: string) => d.collecteurs.find((c) => c.id === id)?.nom ?? id

// ================================================================ fil en direct
export function decrire(e: Evenement, d: Donnees) {
  const v = d.tontines.find((x) => x.tontine.id === e.tontine)
  const tontine = v?.tontine.nom ?? e.tontine ?? ''
  const membre = (id?: string) => nomMembre(v?.tontine.membres.find((m) => m.membre === id), id ?? '')
  switch (e.type) {
    case 'cotisation_enregistree':
      return { icone: <Receipt size={16} />, ton: 'succes' as const, titre: `${membre(e.membre)} a cotisé ${francs(e.montant ?? 0)}`,
        texte: `Tour ${e.tour} · ${nomCollecteur(d, e.collecteur ?? '')} · ${tontine}` }
    case 'beneficiaire_designe':
      return { icone: <Banknote size={16} />, ton: 'succes' as const, titre: `Cagnotte du tour ${e.tour} versée`,
        texte: `${francs(e.montant ?? 0)} à ${membre(e.beneficiaire)} · ${tontine}` }
    case 'votre_tour':
      return { icone: <Trophy size={16} />, ton: 'attente' as const, titre: `Tour ${e.tour} ouvert`,
        texte: `Bénéficiaire : ${membre(e.beneficiaire)} · ${tontine}` }
    case 'fiche_modifiee':
      return { icone: <PencilLine size={16} />, ton: 'primaire' as const, titre: `Fiche de ${membre(e.membre)} modifiée`,
        texte: `${(e.champs ?? []).join(', ')} · par ${e.par ?? '?'}` }
    case 'signalement':
      return { icone: <Megaphone size={16} />, ton: 'alerte' as const, titre: `Signalement de ${nomCollecteur(d, e.collecteur ?? '')}`,
        texte: e.message ?? '' }
    default:
      return { icone: <CircleDashed size={16} />, ton: 'neutre' as const, titre: 'Événement', texte: tontine }
  }
}

export function FilEnDirect({ fil, d, limite = 12 }: { fil: Evenement[]; d: Donnees; limite?: number }) {
  if (!fil.length) {
    return <Vide icone={<Clock size={20} />} titre="En attente d’événements"
      texte="Chaque cotisation, versement, changement de fiche ou signalement s’affiche ici dès qu’il arrive." />
  }
  return (
    <ol className="-my-1">
      {fil.slice(0, limite).map((e) => {
        const x = decrire(e, d)
        return (
          <li key={e.id_evenement ?? e.recu_le} className="arrivee flex gap-3 border-b border-bordure py-3 last:border-0">
            <span className={cx('mt-0.5 grid size-8 shrink-0 place-items-center rounded-full',
              { succes: 'bg-succes/14 text-succes', attente: 'bg-attente/16 text-attente', primaire: 'bg-primaire/12 text-primaire', alerte: 'bg-alerte/14 text-alerte', neutre: 'bg-attenue/12 text-attenue' }[x.ton])}>
              {x.icone}
            </span>
            <div className="min-w-0 flex-1">
              <p className="truncate text-sm font-medium">{x.titre}</p>
              <p className="truncate text-xs text-attenue">{x.texte}</p>
            </div>
            <time className="shrink-0 text-xs text-attenue tabular-nums">
              {new Date(e.recu_le).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit', second: '2-digit' })}
            </time>
          </li>
        )
      })}
    </ol>
  )
}

// ================================================================ une tontine
export function PageTontine({ v, d, recharger, ouvrirMembre }: { v: VueTontine; d: Donnees; recharger: Recharger; ouvrirMembre: (membre: string) => void }) {
  const [lancer, setLancer] = useState(false)
  const [conflit, setConflit] = useState<FicheEnConflit | null>(null)
  const t = v.tontine
  const membres = new Map(t.membres.map((m) => [m.membre, m]))
  const attendu = t.montant * t.nb_membres
  const cour = t.tour_courant
  const detail = cour ? v.tours[cour] : undefined
  const soldes = soldesParTour(t, v.cotisations)
  const benef = cour ? t.tours.find((x) => x.numero === cour)?.beneficiaire : undefined
  const points: PointTour[] = t.tours.map((x) => ({
    tour: x.numero,
    solde: x.numero === cour && detail ? detail.solde : soldes[x.numero] ?? 0,
    etat: x.etat === 'VERSE' ? 'verse' : x.etat === 'VERSEMENT_EN_COURS' ? 'versement' : x.numero === cour ? 'en_cours' : 'a_venir',
    beneficiaire: nomMembre(membres.get(x.beneficiaire), x.beneficiaire),
  }))
  const parCol = parCollecteur(v.cotisations).map((x) => ({ ...x, nom: nomCollecteur(d, x.collecteur) }))
  const payes = new Set(detail?.payes ?? [])
  const rang = new Map(t.ordre.map((m, i) => [m, i + 1]))

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center gap-3">
        {phase(t.phase)}
        <span className="text-sm text-attenue">{francs(t.montant)} par tour · {t.nb_membres} membres · cagnotte {francs(attendu)} · {rythme(t.frequence)}</span>
        <span className="flex-1" />
        {t.phase === 'CREEE' && <Bouton onClick={() => setLancer(true)}><Rocket size={16} /> Lancer la tontine</Bouton>}
      </div>

      {t.phase === 'CREEE' ? (
        <Carte titre="Inscriptions" sousTitre="Les collecteurs inscrivent les membres depuis l’application mobile">
          <div className="flex items-center gap-6">
            <Anneau part={t.membres.length / t.nb_membres}>
              <div><p className="text-2xl font-bold">{t.membres.length}/{t.nb_membres}</p><p className="text-xs text-attenue">inscrits</p></div>
            </Anneau>
            <p className="text-sm text-attenue">La tontine pourra être lancée quand tous les membres seront inscrits. L’ordre des bénéficiaires sera alors tiré au sort.</p>
          </div>
        </Carte>
      ) : (
        <div className="grid gap-6 xl:grid-cols-[380px_1fr]">
          <Carte titre={cour ? `Tour ${cour} en cours` : 'Tontine terminée'} sousTitre={cour && benef ? `Bénéficiaire : ${nomMembre(membres.get(benef), benef)}` : 'Tous les tours sont versés'}>
            {cour && detail ? (
              <div className="space-y-5">
                <div className="flex items-center gap-5">
                  <Anneau part={detail.payes.length / t.nb_membres}>
                    <div><p className="text-2xl font-bold tabular-nums">{detail.payes.length}/{t.nb_membres}</p><p className="text-xs text-attenue">ont payé</p></div>
                  </Anneau>
                  <div>
                    <p className="text-sm text-attenue">Collecté</p>
                    <p className="text-2xl font-bold tabular-nums">{francs(detail.solde)}</p>
                    <p className="text-sm text-attenue">sur {francs(attendu)} · {pourcent(detail.solde, attendu)} %</p>
                  </div>
                </div>
                {detail.manquants.length > 0 && (
                  <div>
                    <p className="mb-2 text-sm font-medium">À encaisser ({detail.manquants.length})</p>
                    <div className="flex flex-wrap gap-1.5">
                      {detail.manquants.map((m) => <Pastille key={m} ton="attente" icone={<Clock size={12} />}>{nomMembre(membres.get(m), m)}</Pastille>)}
                    </div>
                  </div>
                )}
              </div>
            ) : (
              <Vide icone={<CheckCircle2 size={20} />} titre="Toutes les cagnottes ont été versées" />
            )}
          </Carte>
          <Carte titre="Collecte par tour" sousTitre="Montant collecté pour chaque tour, comparé à la cagnotte attendue">
            <CollecteParTour points={points} attendu={attendu} />
          </Carte>
        </div>
      )}

      {t.phase !== 'CREEE' && (
        <div className="grid items-start gap-6 xl:grid-cols-2">
          <Carte titre="Encaissé par collecteur" sousTitre="Toute la tontine, sans les doublons">
            {parCol.length ? <EncaisseParCollecteur donnees={parCol} /> : <Vide icone={<Coins size={20} />} titre="Aucune cotisation encore" />}
          </Carte>
          <Carte titre="Cotisations saisies par jour" sousTitre="14 derniers jours (heure du téléphone du collecteur)">
            <ActiviteJours jours={activite(v.cotisations)} />
          </Carte>
        </div>
      )}

      {(v.conflits.length > 0 || v.signalements.length > 0) && (
        <Carte titre="À traiter pour cette tontine">
          <ListeATraiter v={v} d={d} ouvrirConflit={setConflit} />
        </Carte>
      )}

      <Carte titre={`Membres (${t.membres.length}/${t.nb_membres})`} sousTitre="Numéros masqués (RG7) · cliquez sur un membre pour ouvrir sa fiche">
        <div className="-mx-5 overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="text-left text-xs tracking-wide text-attenue uppercase">
              <tr className="border-b border-bordure">
                <th className="px-5 py-2.5 font-medium">Membre</th>
                <th className="px-3 py-2.5 font-medium">Téléphone</th>
                <th className="px-3 py-2.5 font-medium">Collecteur</th>
                {t.phase !== 'CREEE' && <th className="px-3 py-2.5 font-medium">Son tour</th>}
                {cour && <th className="px-5 py-2.5 font-medium">Tour {cour}</th>}
              </tr>
            </thead>
            <tbody>
              {[...t.membres].sort((a, b) => (rang.get(a.membre) ?? 99) - (rang.get(b.membre) ?? 99)).map((m) => {
                const r = rang.get(m.membre)
                const etatTour = r ? t.tours.find((x) => x.numero === r)?.etat : undefined
                return (
                  <tr key={m.membre} onClick={() => ouvrirMembre(m.membre)} title="Ouvrir la fiche"
                    className="cursor-pointer border-b border-bordure transition last:border-0 hover:bg-primaire/6">
                    <td className="px-5 py-2.5">
                      <div className="flex items-center gap-3">
                        <Avatar nom={nomMembre(m)} taille={32} />
                        <div>
                          <p className="font-medium">{nomMembre(m)}</p>
                          {m.en_conflit && <Pastille ton="alerte" icone={<FileWarning size={12} />}>Fiche en conflit</Pastille>}
                        </div>
                      </div>
                    </td>
                    <td className="px-3 py-2.5 font-mono text-xs text-attenue">{m.telephone}</td>
                    <td className="px-3 py-2.5 text-attenue">{nomCollecteur(d, m.collecteur)}</td>
                    {t.phase !== 'CREEE' && (
                      <td className="px-3 py-2.5">
                        {r && (etatTour === 'VERSE' ? <Pastille ton="succes" icone={<Banknote size={12} />}>Tour {r} · reçu</Pastille>
                          : r === cour ? <Pastille ton="attente" icone={<Trophy size={12} />}>Tour {r} · maintenant</Pastille>
                            : <span className="text-attenue">Tour {r}</span>)}
                      </td>
                    )}
                    {cour && (
                      <td className="px-5 py-2.5">
                        {payes.has(m.membre) ? <Pastille ton="succes" icone={<CheckCircle2 size={12} />}>Payé</Pastille>
                          : <Pastille ton="neutre" icone={<Clock size={12} />}>En attente</Pastille>}
                      </td>
                    )}
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>
      </Carte>

      <LancerTontine t={t} ouverte={lancer} fermer={() => setLancer(false)} apres={recharger} />
      {conflit && <Trancher tontine={t.id} fiche={conflit} ouverte fermer={() => setConflit(null)} apres={recharger} />}
    </div>
  )
}

function ListeATraiter({ v, d, ouvrirConflit }: { v: VueTontine; d: Donnees; ouvrirConflit: (f: FicheEnConflit) => void }) {
  const membres = new Map(v.tontine.membres.map((m) => [m.membre, m]))
  return (
    <ul className="divide-y divide-bordure">
      {v.conflits.map((f) => (
        <li key={f.membre} className="flex items-center gap-3 py-3">
          <span className="grid size-9 place-items-center rounded-full bg-alerte/14 text-alerte"><FileWarning size={17} /></span>
          <div className="min-w-0 flex-1">
            <p className="font-medium">Fiche de {nomMembre(membres.get(f.membre), f.membre)} en conflit</p>
            <p className="text-sm text-attenue">{f.versions.length} versions concurrentes · par {[...new Set(f.versions.map((x) => x.auteur))].join(' et ')} · {v.tontine.nom}</p>
          </div>
          <Bouton variante="contour" onClick={() => ouvrirConflit(f)}>Trancher</Bouton>
        </li>
      ))}
      {v.signalements.map((s) => (
        <li key={s.id} className="flex items-center gap-3 py-3">
          <span className="grid size-9 place-items-center rounded-full bg-attente/16 text-attente"><Megaphone size={17} /></span>
          <div className="min-w-0 flex-1">
            <p className="font-medium">{s.message}</p>
            <p className="text-sm text-attenue">{nomCollecteur(d, s.collecteur)}{s.membre ? ` · à propos de ${nomMembre(membres.get(s.membre), s.membre)}` : ''} · {s.cree_le?.slice(0, 16).replace('T', ' à ')} · {v.tontine.nom}</p>
          </div>
        </li>
      ))}
    </ul>
  )
}

// ================================================================ collecteurs
export function PageCollecteurs({ d, recharger }: { d: Donnees; recharger: Recharger }) {
  const [form, setForm] = useState<{ c?: Collecteur } | null>(null)
  const [reinit, setReinit] = useState<Collecteur | null>(null)
  const encaisse = new Map<string, { total: number; nombre: number }>()
  for (const v of d.tontines) for (const x of parCollecteur(v.cotisations)) {
    const a = encaisse.get(x.collecteur) ?? { total: 0, nombre: 0 }
    encaisse.set(x.collecteur, { total: a.total + x.total, nombre: a.nombre + x.nombre })
  }
  const nomsTontines = new Map(d.tontines.map((v) => [v.tontine.id, v.tontine.nom]))
  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <p className="text-sm text-attenue">{d.collecteurs.length} collecteur(s). Chacun ne saisit que pour les tontines qui lui sont confiées.</p>
        <Bouton onClick={() => setForm({})}><Plus size={16} /> Nouveau collecteur</Bouton>
      </div>
      {d.collecteurs.length === 0 && <Carte><Vide icone={<Users size={20} />} titre="Aucun collecteur" /></Carte>}
      <div className="grid gap-4 lg:grid-cols-2 2xl:grid-cols-3">
        {d.collecteurs.map((c) => {
          const e = encaisse.get(c.id) ?? { total: 0, nombre: 0 }
          return (
            <Carte key={c.id}>
              <a href={`#/collecteur/${encodeURIComponent(c.id)}`} className="group flex items-start gap-3">
                <Avatar nom={c.nom} taille={44} />
                <div className="min-w-0 flex-1">
                  <p className="truncate font-semibold group-hover:text-primaire group-hover:underline">{c.nom}</p>
                  <p className="truncate text-sm text-attenue">{c.id}</p>
                </div>
                {c.demande_reinit ? <Pastille ton="attente" icone={<KeyRound size={12} />}>Mot de passe oublié</Pastille>
                  : c.provisoire ? <Pastille ton="neutre" icone={<KeyRound size={12} />}>Provisoire</Pastille>
                    : <Pastille ton="succes" icone={<CheckCircle2 size={12} />}>Actif</Pastille>}
              </a>
              <div className="mt-4 grid grid-cols-2 gap-3 rounded-xl bg-fond p-3">
                <div><p className="text-xs text-attenue">Encaissé</p><p className="font-semibold tabular-nums">{francs(e.total)}</p></div>
                <div><p className="text-xs text-attenue">Cotisations</p><p className="font-semibold tabular-nums">{e.nombre}</p></div>
              </div>
              <div className="mt-3 flex flex-wrap gap-1.5">
                {c.tontines.length ? c.tontines.map((id) => <Pastille key={id} ton="primaire">{nomsTontines.get(id) ?? id}</Pastille>)
                  : <span className="text-sm text-attenue">Aucune tontine confiée</span>}
              </div>
              <div className="mt-4 flex gap-2">
                <Bouton variante="contour" className="flex-1" onClick={() => aller(`/collecteur/${encodeURIComponent(c.id)}`)}><Eye size={16} /> Fiche</Bouton>
                <Bouton variante="contour" className="flex-1" onClick={() => setForm({ c })}><UserCog size={16} /> Modifier</Bouton>
                <Bouton variante={c.demande_reinit ? 'plein' : 'contour'} className="flex-1" onClick={() => setReinit(c)}><KeyRound size={16} /> Mot de passe</Bouton>
              </div>
            </Carte>
          )
        })}
      </div>
      {form && (
        <FormCollecteur key={form.c?.id ?? 'nouveau'} existant={form.c} ouverte fermer={() => setForm(null)} apres={recharger}
          tontines={d.tontines.map((v) => ({ id: v.tontine.id, nom: v.tontine.nom }))} />
      )}
      {reinit && <Reinitialiser key={reinit.id} c={reinit} ouverte fermer={() => setReinit(null)} apres={recharger} />}
    </div>
  )
}

// ================================================================ à traiter
export function PageATraiter({ d, recharger }: { d: Donnees; recharger: Recharger }) {
  const [conflit, setConflit] = useState<{ tontine: string; f: FicheEnConflit } | null>(null)
  const [reinit, setReinit] = useState<Collecteur | null>(null)
  const demandes = d.collecteurs.filter((c) => c.demande_reinit)
  const avecQuelqueChose = d.tontines.filter((v) => v.conflits.length || v.signalements.length)
  if (!demandes.length && !avecQuelqueChose.length) {
    return <Carte><Vide icone={<CheckCircle2 size={20} />} titre="Rien à traiter" texte="Pas de fiche en conflit, de signalement ni de mot de passe oublié." /></Carte>
  }
  return (
    <div className="space-y-6">
      {demandes.length > 0 && (
        <Carte titre="Mots de passe oubliés" sousTitre="Le collecteur a demandé un nouveau mot de passe depuis l’application">
          <ul className="divide-y divide-bordure">
            {demandes.map((c) => (
              <li key={c.id} className="flex items-center gap-3 py-3">
                <Avatar nom={c.nom} />
                <div className="flex-1"><p className="font-medium">{c.nom}</p><p className="text-sm text-attenue">{c.id} · demandé le {c.demande_reinit?.slice(0, 16).replace('T', ' à ')}</p></div>
                <Bouton onClick={() => setReinit(c)}><KeyRound size={16} /> Réinitialiser</Bouton>
              </li>
            ))}
          </ul>
        </Carte>
      )}
      {avecQuelqueChose.map((v) => (
        <Carte key={v.tontine.id} titre={v.tontine.nom} sousTitre={`${v.conflits.length} conflit(s) · ${v.signalements.length} signalement(s)`}>
          <ListeATraiter v={v} d={d} ouvrirConflit={(f) => setConflit({ tontine: v.tontine.id, f })} />
        </Carte>
      ))}
      {conflit && <Trancher tontine={conflit.tontine} fiche={conflit.f} ouverte fermer={() => setConflit(null)} apres={recharger} />}
      {reinit && <Reinitialiser key={reinit.id} c={reinit} ouverte fermer={() => setReinit(null)} apres={recharger} />}
    </div>
  )
}

