// Actions de l'organisatrice : mêmes opérations que l'outil en ligne de commande
// (scripts/organisatrice.py), par les mêmes routes de l'API.
import { ChevronDown, Dices, Shuffle } from 'lucide-react'
import { useState, type FormEvent } from 'react'
import { useAnnoncer } from './annonces'
import { appel } from './api'
import { FREQUENCES, MONTANT_MAX, francs, lireMontant, nomMembre, rythme } from './calculs'
import type { Collecteur, FicheEnConflit, Tontine } from './types'
import { Bouton, Champ, Modale, cx, styleSaisie } from './ui'

/** Envoi d'un formulaire : bouton occupé, erreur affichée, message de réussite. */
function useEnvoi(fermer: () => void, apres: () => void) {
  const annoncer = useAnnoncer()
  const [occupe, setOccupe] = useState(false)
  const [erreur, setErreur] = useState<string | null>(null)
  const envoyer = async (action: () => Promise<unknown>, reussite: string, detail?: string) => {
    setOccupe(true)
    setErreur(null)
    try {
      await action()
      annoncer('succes', reussite, detail)
      fermer()
      apres()
    } catch (e) {
      setErreur((e as Error).message)
    } finally {
      setOccupe(false)
    }
  }
  return { occupe, erreur, envoyer }
}

function Erreur({ texte }: { texte: string | null }) {
  return texte ? <p className="rounded-xl bg-alerte/10 px-3 py-2 text-sm text-alerte">{texte}</p> : null
}

const versIdentifiant = (nom: string) =>
  nom.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')

export function motDePasseProvisoire() {
  const mots = ['baobab', 'lagune', 'marche', 'pagne', 'soleil', 'pirogue', 'karite', 'cauris']
  const a = new Uint32Array(2)
  crypto.getRandomValues(a)
  return `${mots[a[0] % mots.length]}-${1000 + (a[1] % 9000)}`
}

// ------------------------------------------------------------ créer une tontine
const MONTANTS_COURANTS = [500, 1000, 2000, 5000, 10_000, 25_000]

export function CreerTontine({ ouverte, fermer, apres }: { ouverte: boolean; fermer: () => void; apres: () => void }) {
  const [nom, setNom] = useState('')
  const [montantTexte, setMontantTexte] = useState('2000')
  const [membresTexte, setMembresTexte] = useState('10')
  const [frequence, setFrequence] = useState('HEBDOMADAIRE')
  const { occupe, erreur, envoyer } = useEnvoi(fermer, apres)
  const id = versIdentifiant(nom)
  const montant = lireMontant(montantTexte)
  const membres = lireMontant(membresTexte)
  const erreurMontant = montantTexte === '' ? 'Indiquez un montant'
    : !montant ? 'Le montant doit être supérieur à 0'
      : montant > MONTANT_MAX ? `Au plus ${francs(MONTANT_MAX)} par cotisation` : undefined
  const erreurMembres = !membres || membres < 2 ? 'Au moins 2 membres' : membres > 500 ? 'Au plus 500 membres' : undefined
  const valide = !!id && !erreurMontant && !erreurMembres
  const valider = (e: FormEvent) => {
    e.preventDefault()
    if (!valide) return
    void envoyer(() => appel('PUT', `/tontines/${id}`, { nom: nom.trim(), montant, nb_membres: membres, frequence }),
      'Tontine créée', `${nom} · ${membres} membres · ${francs(montant!)} ${rythme(frequence)}`)
  }
  return (
    <Modale titre="Nouvelle tontine" ouverte={ouverte} fermer={fermer}>
      <form onSubmit={valider} className="space-y-4" noValidate>
        <Champ libelle="Nom" aide={id ? `Identifiant : ${id}` : 'Par exemple « Commerçantes de Dantokpa »'}>
          <input className={styleSaisie} value={nom} onChange={(e) => setNom(e.target.value)} autoFocus required />
        </Champ>
        <Champ libelle="Montant d’une cotisation" erreur={erreurMontant}
          aide={montant ? `${francs(montant)} par membre et par tour (montant fixe, RG1)` : undefined}>
          <div className="relative">
            <input inputMode="numeric" className={cx(styleSaisie, 'pr-16 tabular-nums', erreurMontant && 'border-alerte')}
              value={montantTexte} onChange={(e) => setMontantTexte(e.target.value.replace(/[^0-9\s]/g, ''))}
              onBlur={() => montant && setMontantTexte(String(montant))} placeholder="Ex. 2500" />
            <span className="pointer-events-none absolute top-1/2 right-3 -translate-y-1/2 text-sm font-medium text-attenue">F CFA</span>
          </div>
          <div className="mt-2 flex flex-wrap gap-1.5">
            {MONTANTS_COURANTS.map((m) => (
              <button type="button" key={m} onClick={() => setMontantTexte(String(m))}
                className={cx('rounded-full border px-2.5 py-1 text-xs font-medium tabular-nums transition',
                  montant === m ? 'border-primaire bg-primaire/10 text-primaire' : 'border-bordure text-attenue hover:text-encre')}>
                {francs(m)}
              </button>
            ))}
          </div>
        </Champ>
        <div className="grid grid-cols-[120px_1fr] gap-3">
          <Champ libelle="Membres" erreur={erreurMembres} aide={erreurMembres ? undefined : '= nombre de tours'}>
            <input inputMode="numeric" className={cx(styleSaisie, 'tabular-nums', erreurMembres && 'border-alerte')}
              value={membresTexte} onChange={(e) => setMembresTexte(e.target.value.replace(/[^0-9]/g, ''))} />
          </Champ>
          <Champ libelle="Fréquence des cotisations">
            <div className="relative">
              <select className={cx(styleSaisie, 'appearance-none pr-9')} value={frequence} onChange={(e) => setFrequence(e.target.value)}>
                {FREQUENCES.map((f) => <option key={f.code} value={f.code}>{f.libelle}</option>)}
              </select>
              <ChevronDown size={16} className="pointer-events-none absolute top-1/2 right-3 -translate-y-1/2 text-attenue" />
            </div>
          </Champ>
        </div>
        {montant && membres && !erreurMontant && !erreurMembres ? (
          <div className="grid grid-cols-2 gap-2 rounded-xl bg-primaire/8 p-3 text-sm">
            <div><p className="text-attenue">Cagnotte de chaque tour</p><p className="text-base font-bold tabular-nums">{francs(montant * membres)}</p></div>
            <div><p className="text-attenue">Durée</p><p className="text-base font-bold">{membres} tours, {rythme(frequence)}</p></div>
          </div>
        ) : null}
        <Erreur texte={erreur} />
        <div className="flex justify-end gap-2 pt-1">
          <Bouton type="button" variante="discret" onClick={fermer}>Annuler</Bouton>
          <Bouton disabled={occupe || !valide}>Créer la tontine</Bouton>
        </div>
      </form>
    </Modale>
  )
}

// ------------------------------------------------------------ lancer une tontine
export function LancerTontine({ t, ouverte, fermer, apres }: { t: Tontine; ouverte: boolean; fermer: () => void; apres: () => void }) {
  const { occupe, erreur, envoyer } = useEnvoi(fermer, apres)
  const complet = t.membres.length >= t.nb_membres
  return (
    <Modale titre={`Lancer « ${t.nom} »`} ouverte={ouverte} fermer={fermer}>
      <div className="space-y-4 text-sm">
        <div className="flex items-start gap-3 rounded-xl bg-primaire/8 p-3">
          <Dices className="mt-0.5 shrink-0 text-primaire" size={20} />
          <p>L’ordre des bénéficiaires est <b>tiré au sort</b> par le serveur puis figé dans le journal Raft : il est le même sur les trois répliques et ne change plus.</p>
        </div>
        <p className="text-attenue">{t.membres.length}/{t.nb_membres} membres inscrits{complet ? '.' : ' : il faut que la tontine soit complète.'}</p>
        <Erreur texte={erreur} />
        <div className="flex justify-end gap-2">
          <Bouton variante="discret" onClick={fermer}>Annuler</Bouton>
          <Bouton disabled={occupe || !complet}
            onClick={() => void envoyer(() => appel('PUT', `/tontines/${t.id}/lancement`, {}), 'Tontine lancée', 'Ordre des bénéficiaires tiré au sort')}>
            <Shuffle size={16} /> Tirer au sort et lancer
          </Bouton>
        </div>
      </div>
    </Modale>
  )
}

// ------------------------------------------------------------ collecteur : créer / modifier
export function FormCollecteur({ existant, tontines, ouverte, fermer, apres }: {
  existant?: Collecteur; tontines: { id: string; nom: string }[]; ouverte: boolean; fermer: () => void; apres: () => void
}) {
  const [email, setEmail] = useState(existant?.id ?? '')
  const [nom, setNom] = useState(existant?.nom ?? '')
  const [choisies, setChoisies] = useState<string[]>(existant?.tontines ?? [])
  const [mdp, setMdp] = useState(existant ? '' : motDePasseProvisoire())
  const { occupe, erreur, envoyer } = useEnvoi(fermer, apres)
  const valider = (e: FormEvent) => {
    e.preventDefault()
    const corps: Record<string, unknown> = { nom, tontines: choisies }
    if (!existant) corps.mot_de_passe = mdp
    void envoyer(() => appel('PUT', `/collecteurs/${encodeURIComponent(email.trim().toLowerCase())}`, corps),
      existant ? 'Collecteur mis à jour' : 'Collecteur créé',
      existant ? nom : `Mot de passe provisoire : ${mdp} (à changer à la 1re connexion)`)
  }
  return (
    <Modale titre={existant ? `Modifier ${existant.nom}` : 'Nouveau collecteur'} ouverte={ouverte} fermer={fermer}>
      <form onSubmit={valider} className="space-y-4">
        <Champ libelle="Adresse e-mail" aide="Elle sert d’identifiant au collecteur">
          <input type="email" className={styleSaisie} value={email} onChange={(e) => setEmail(e.target.value)} disabled={!!existant} required autoFocus={!existant} />
        </Champ>
        <Champ libelle="Nom complet">
          <input className={styleSaisie} value={nom} onChange={(e) => setNom(e.target.value)} required />
        </Champ>
        <Champ libelle="Tontines confiées" aide="Il ne pourra saisir que pour celles-ci">
          <div className="flex flex-wrap gap-2">
            {tontines.length === 0 && <span className="text-sm text-attenue">Aucune tontine pour l’instant.</span>}
            {tontines.map((t) => {
              const oui = choisies.includes(t.id)
              return (
                <button type="button" key={t.id} onClick={() => setChoisies(oui ? choisies.filter((x) => x !== t.id) : [...choisies, t.id])}
                  className={cx('rounded-full border px-3 py-1.5 text-sm transition', oui ? 'border-primaire bg-primaire/10 font-medium text-primaire' : 'border-bordure')}>
                  {t.nom}
                </button>
              )
            })}
          </div>
        </Champ>
        {!existant && (
          <Champ libelle="Mot de passe provisoire" aide="À lui transmettre ; il devra le changer à la première connexion">
            <input className={cx(styleSaisie, 'font-mono')} value={mdp} onChange={(e) => setMdp(e.target.value)} minLength={8} required />
          </Champ>
        )}
        <Erreur texte={erreur} />
        <div className="flex justify-end gap-2 pt-1">
          <Bouton type="button" variante="discret" onClick={fermer}>Annuler</Bouton>
          <Bouton disabled={occupe}>{existant ? 'Enregistrer' : 'Créer le collecteur'}</Bouton>
        </div>
      </form>
    </Modale>
  )
}

// ------------------------------------------------------------ mot de passe oublié
export function Reinitialiser({ c, ouverte, fermer, apres }: { c: Collecteur; ouverte: boolean; fermer: () => void; apres: () => void }) {
  const [mdp, setMdp] = useState(motDePasseProvisoire)
  const { occupe, erreur, envoyer } = useEnvoi(fermer, apres)
  return (
    <Modale titre={`Nouveau mot de passe pour ${c.nom}`} ouverte={ouverte} fermer={fermer}>
      <div className="space-y-4 text-sm">
        <p className="text-attenue">Ses sessions ouvertes sont fermées sur tous ses téléphones. Il devra choisir son propre mot de passe à la connexion.</p>
        <Champ libelle="Mot de passe provisoire">
          <input className={cx(styleSaisie, 'font-mono')} value={mdp} onChange={(e) => setMdp(e.target.value)} minLength={8} />
        </Champ>
        <Erreur texte={erreur} />
        <div className="flex justify-end gap-2">
          <Bouton variante="discret" onClick={fermer}>Annuler</Bouton>
          <Bouton disabled={occupe || mdp.length < 8}
            onClick={() => void envoyer(() => appel('PUT', `/collecteurs/${encodeURIComponent(c.id)}/mot-de-passe`, { mot_de_passe: mdp }),
              'Mot de passe réinitialisé', `${c.nom} : ${mdp}`)}>
            Réinitialiser
          </Bouton>
        </div>
      </div>
    </Modale>
  )
}

// ------------------------------------------------------------ trancher un conflit de fiche
export function Trancher({ tontine, fiche, ouverte, fermer, apres }: {
  tontine: string; fiche: FicheEnConflit; ouverte: boolean; fermer: () => void; apres: () => void
}) {
  const [choix, setChoix] = useState(0)
  const [telephone, setTelephone] = useState('')
  const [npi, setNpi] = useState('')
  const { occupe, erreur, envoyer } = useEnvoi(fermer, apres)
  const telDifferents = new Set(fiche.versions.map((v) => v.telephone)).size > 1
  const npiDifferents = new Set(fiche.versions.map((v) => v.npi)).size > 1
  const champs: [keyof FicheEnConflit['versions'][0], string][] = [
    ['prenom', 'Prénom'], ['nom', 'Nom'], ['age', 'Âge'], ['telephone', 'Téléphone'], ['npi', 'NPI'],
    ['quartier', 'Quartier'], ['profession', 'Profession'], ['auteur', 'Écrite par'],
  ]
  const differe = (k: string) => new Set(fiche.versions.map((v) => String(v[k as keyof typeof v]))).size > 1
  const valider = () => {
    const v = fiche.versions[choix]
    const corps: Record<string, unknown> = {
      nom: v.nom, prenom: v.prenom, age: v.age, quartier: v.quartier, profession: v.profession,
      collecteur: v.collecteur, auteur: 'organisatrice', contexte: fiche.contexte,
    }
    if (telephone) corps.telephone = telephone
    if (npi) corps.npi = npi
    void envoyer(() => appel('PUT', `/tontines/${tontine}/membres/${fiche.membre}`, corps),
      'Conflit tranché', `Fiche de ${nomMembre({ ...v, membre: fiche.membre })} : version ${choix + 1} gardée`)
  }
  return (
    <Modale titre={`Fiche en conflit : ${fiche.membre}`} ouverte={ouverte} fermer={fermer} large>
      <p className="mb-4 text-sm text-attenue">Deux collecteurs ont modifié cette fiche sans se voir (hors connexion). Les deux versions sont gardées ; choisissez celle qui est juste. Les différences sont surlignées.</p>
      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <thead>
            <tr>
              <th className="w-32" />
              {fiche.versions.map((_, i) => (
                <th key={i} className="p-1">
                  <button onClick={() => setChoix(i)}
                    className={cx('w-full rounded-xl border px-3 py-2 text-left font-semibold transition', choix === i ? 'border-primaire bg-primaire/10 text-primaire' : 'border-bordure')}>
                    <input type="radio" readOnly checked={choix === i} className="mr-2 accent-[var(--primaire)]" />
                    Version {i + 1}
                  </button>
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {champs.map(([k, libelle]) => (
              <tr key={k} className="border-t border-bordure">
                <td className="py-2 pr-3 text-attenue">{libelle}</td>
                {fiche.versions.map((v, i) => (
                  <td key={i} className={cx('px-3 py-2', differe(k) && 'bg-attente/10 font-medium')}>{String(v[k] ?? '') || '—'}</td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {(telDifferents || npiDifferents) && (
        <div className="mt-4 grid gap-3 sm:grid-cols-2">
          {telDifferents && (
            <Champ libelle="Numéro de téléphone juste" aide="Les numéros diffèrent : le serveur ne montre que des numéros masqués (RG7), saisissez le bon.">
              <input className={styleSaisie} value={telephone} onChange={(e) => setTelephone(e.target.value)} placeholder="01 97 00 00 00" />
            </Champ>
          )}
          {npiDifferents && (
            <Champ libelle="NPI juste" aide="10 chiffres">
              <input className={styleSaisie} value={npi} onChange={(e) => setNpi(e.target.value)} pattern="[0-9]{10}" />
            </Champ>
          )}
        </div>
      )}
      <div className="mt-4"><Erreur texte={erreur} /></div>
      <div className="mt-4 flex justify-end gap-2">
        <Bouton variante="discret" onClick={fermer}>Annuler</Bouton>
        <Bouton disabled={occupe || (telDifferents && telephone.length < 4) || (npiDifferents && !/^\d{10}$/.test(npi))} onClick={valider}>
          Garder la version {choix + 1}
        </Bouton>
      </div>
    </Modale>
  )
}
