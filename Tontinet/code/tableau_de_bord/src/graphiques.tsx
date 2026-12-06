// Graphiques du tableau de bord (Recharts). Une seule série par graphique :
// pas de légende, le titre de la carte la nomme. Les couleurs d'état (versé,
// en cours, versement) vont toujours avec un libellé dans l'info-bulle et la
// légende sous le graphique.
import { useEffect, useState, type ReactNode } from 'react'
import {
  Bar, BarChart, CartesianGrid, Cell, LabelList, ReferenceLine, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from 'recharts'
import { francs } from './calculs'

/** Couleurs du thème courant (variables CSS), relues quand le thème change. */
export function useCouleurs() {
  const lire = () => {
    const s = getComputedStyle(document.documentElement)
    const v = (n: string) => s.getPropertyValue(n).trim()
    return {
      primaire: v('--primaire'), succes: v('--succes'), attente: v('--attente'), alerte: v('--alerte'),
      attenue: v('--attenue'), grille: v('--grille'), carte: v('--carte'), bordure: v('--bordure'), encre: v('--encre'),
    }
  }
  const [c, setC] = useState(lire)
  useEffect(() => {
    const o = new MutationObserver(() => setC(lire()))
    o.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] })
    return () => o.disconnect()
  }, [])
  return c
}

const compact = (n: number) =>
  n >= 1_000_000 ? `${(n / 1_000_000).toLocaleString('fr-FR', { maximumFractionDigits: 1 })} M`
    : n >= 1000 ? `${(n / 1000).toLocaleString('fr-FR', { maximumFractionDigits: 1 })} k` : `${n}`

function Bulle({ titre, lignes }: { titre: ReactNode; lignes: [string, ReactNode][] }) {
  return (
    <div className="rounded-xl border border-bordure bg-carte px-3 py-2 text-sm shadow-lg">
      <p className="mb-1 font-semibold">{titre}</p>
      {lignes.map(([k, v]) => (
        <p key={k} className="flex justify-between gap-6 text-attenue">
          <span>{k}</span>
          <span className="font-medium text-encre tabular-nums">{v}</span>
        </p>
      ))}
    </div>
  )
}

const axe = (c: ReturnType<typeof useCouleurs>) => ({
  tick: { fill: c.attenue, fontSize: 12 },
  axisLine: false,
  tickLine: false,
})

// ------------------------------------------------------------ collecte par tour
export interface PointTour {
  tour: number
  solde: number
  etat: 'verse' | 'versement' | 'en_cours' | 'a_venir'
  beneficiaire: string
}

export const libellesEtat: Record<PointTour['etat'], string> = {
  verse: 'Cagnotte versée',
  versement: 'Versement en cours',
  en_cours: 'Tour en cours',
  a_venir: 'À venir',
}

export function CollecteParTour({ points, attendu }: { points: PointTour[]; attendu: number }) {
  const c = useCouleurs()
  const couleur = (e: PointTour['etat']) =>
    ({ verse: c.succes, versement: c.attente, en_cours: c.primaire, a_venir: c.bordure })[e]
  return (
    <div>
      <div className="h-64">
        <ResponsiveContainer>
          <BarChart data={points} margin={{ top: 18, right: 8, left: 0, bottom: 0 }} barCategoryGap="22%">
            <CartesianGrid vertical={false} stroke={c.grille} />
            <XAxis dataKey="tour" {...axe(c)} tickFormatter={(t) => `T${t}`} />
            <YAxis {...axe(c)} width={44} tickFormatter={compact} domain={[0, Math.max(attendu, 1)]} />
            <ReferenceLine y={attendu} stroke={c.attenue} strokeDasharray="4 4"
              label={{ value: `Cagnotte ${francs(attendu)}`, position: 'insideTopRight', fill: c.attenue, fontSize: 11, dy: -14 }} />
            <Tooltip
              cursor={{ fill: c.grille, opacity: 0.6 }}
              content={({ active, payload }) => {
                if (!active || !payload?.length) return null
                const p = payload[0].payload as PointTour
                return <Bulle titre={`Tour ${p.tour} · ${libellesEtat[p.etat]}`}
                  lignes={[['Collecté', francs(p.solde)], ['Attendu', francs(attendu)], ['Bénéficiaire', p.beneficiaire]]} />
              }}
            />
            <Bar dataKey="solde" radius={[4, 4, 0, 0]} maxBarSize={44} minPointSize={2} animationDuration={500}>
              {points.map((p) => <Cell key={p.tour} fill={couleur(p.etat)} />)}
            </Bar>
          </BarChart>
        </ResponsiveContainer>
      </div>
      <div className="mt-3 flex flex-wrap gap-x-5 gap-y-1.5 text-xs text-attenue">
        {(['verse', 'versement', 'en_cours', 'a_venir'] as const).map((e) => (
          <span key={e} className="inline-flex items-center gap-1.5">
            <span className="size-2.5 rounded-[3px]" style={{ background: couleur(e) }} />
            {libellesEtat[e]}
          </span>
        ))}
      </div>
    </div>
  )
}

// ------------------------------------------------------------ encaissé par collecteur
export function EncaisseParCollecteur({ donnees }: { donnees: { nom: string; total: number; nombre: number }[] }) {
  const c = useCouleurs()
  const hauteur = Math.max(120, donnees.length * 46 + 20)
  return (
    <div style={{ height: hauteur }}>
      <ResponsiveContainer>
        <BarChart data={donnees} layout="vertical" margin={{ top: 0, right: 84, left: 0, bottom: 0 }} barCategoryGap={10}>
          <XAxis type="number" hide domain={[0, 'dataMax']} />
          <YAxis type="category" dataKey="nom" {...axe(c)} width={130} />
          <Tooltip
            cursor={{ fill: c.grille, opacity: 0.6 }}
            content={({ active, payload }) => {
              if (!active || !payload?.length) return null
              const p = payload[0].payload as { nom: string; total: number; nombre: number }
              return <Bulle titre={p.nom} lignes={[['Encaissé', francs(p.total)], ['Cotisations', p.nombre]]} />
            }}
          />
          <Bar dataKey="total" fill={c.primaire} radius={[0, 4, 4, 0]} maxBarSize={26} isAnimationActive={false}>
            <LabelList dataKey="total" position="right" formatter={(v) => francs(Number(v))} fill={c.encre} fontSize={12} />
          </Bar>
        </BarChart>
      </ResponsiveContainer>
    </div>
  )
}

// ------------------------------------------------------------ activité par jour
export function ActiviteJours({ jours }: { jours: { libelle: string; nombre: number; montant: number }[] }) {
  const c = useCouleurs()
  return (
    <div className="h-48">
      <ResponsiveContainer>
        <BarChart data={jours} margin={{ top: 8, right: 4, left: 0, bottom: 0 }} barCategoryGap="18%">
          <CartesianGrid vertical={false} stroke={c.grille} />
          <XAxis dataKey="libelle" {...axe(c)} interval={1} />
          <YAxis {...axe(c)} width={28} allowDecimals={false} />
          <Tooltip
            cursor={{ fill: c.grille, opacity: 0.6 }}
            content={({ active, payload }) => {
              if (!active || !payload?.length) return null
              const p = payload[0].payload as { libelle: string; nombre: number; montant: number }
              return <Bulle titre={p.libelle} lignes={[['Cotisations saisies', p.nombre], ['Montant', francs(p.montant)]]} />
            }}
          />
          <Bar dataKey="nombre" fill={c.primaire} radius={[4, 4, 0, 0]} maxBarSize={22} animationDuration={500} />
        </BarChart>
      </ResponsiveContainer>
    </div>
  )
}

// ------------------------------------------------------------ anneau (tour en cours)
export function Anneau({ part, taille = 132, epaisseur = 12, children }: {
  part: number; taille?: number; epaisseur?: number; children?: ReactNode
}) {
  const c = useCouleurs()
  const r = (taille - epaisseur) / 2
  const circ = 2 * Math.PI * r
  const p = Math.min(1, Math.max(0, part))
  return (
    <div className="relative shrink-0" style={{ width: taille, height: taille }}>
      <svg width={taille} height={taille} className="-rotate-90">
        <circle cx={taille / 2} cy={taille / 2} r={r} fill="none" stroke={c.bordure} strokeWidth={epaisseur} />
        <circle cx={taille / 2} cy={taille / 2} r={r} fill="none" stroke={p >= 1 ? c.succes : c.primaire}
          strokeWidth={epaisseur} strokeLinecap="round" strokeDasharray={`${circ * p} ${circ}`}
          style={{ transition: 'stroke-dasharray .7s ease-out' }} />
      </svg>
      <div className="absolute inset-0 grid place-items-center text-center">{children}</div>
    </div>
  )
}

// ------------------------------------------------------------ montants encaissés par jour
export function CourbeEncaisse({ jours }: { jours: { libelle: string; nombre: number; montant: number }[] }) {
  const c = useCouleurs()
  return (
    <ResponsiveContainer width="100%" height="100%">
      <BarChart data={jours} margin={{ top: 10, right: 4, left: 0, bottom: 0 }} barCategoryGap="22%">
        <defs>
          <linearGradient id="degradeEncaisse" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor={c.primaire} stopOpacity={1} />
            <stop offset="100%" stopColor={c.primaire} stopOpacity={0.55} />
          </linearGradient>
        </defs>
        <CartesianGrid vertical={false} stroke={c.grille} />
        <XAxis dataKey="libelle" {...axe(c)} />
        <YAxis {...axe(c)} width={44} tickFormatter={compact} allowDecimals={false} />
        <Tooltip
          cursor={{ fill: c.grille, opacity: 0.6 }}
          content={({ active, payload }) => {
            if (!active || !payload?.length) return null
            const p = payload[0].payload as { libelle: string; nombre: number; montant: number }
            return <Bulle titre={p.libelle} lignes={[['Encaissé', francs(p.montant)], ['Cotisations', p.nombre]]} />
          }}
        />
        <Bar dataKey="montant" fill="url(#degradeEncaisse)" radius={[5, 5, 0, 0]} maxBarSize={36} animationDuration={500} />
      </BarChart>
    </ResponsiveContainer>
  )
}
