// Illustration de la page de connexion : le cercle de la tontine. Les membres
// se tiennent autour de la calebasse où chacun dépose sa cotisation ; la
// cagnotte revient à tour de rôle à l'un d'eux. Dessinée en SVG (aucune image
// externe), avec deux cartes « notification » par-dessus.
import { Banknote, CheckCircle2 } from 'lucide-react'

const membres = [
  { peau: '#8d5524', habit: '#e07a3f', motif: '#f6c177' },
  { peau: '#6b3e1f', habit: '#2f9e8f', motif: '#bff0e6' },
  { peau: '#a0662f', habit: '#d9a441', motif: '#fff1c9' },
  { peau: '#5a3418', habit: '#c2577a', motif: '#ffd0df' },
  { peau: '#7a4a24', habit: '#3f7fc4', motif: '#cfe4ff' },
  { peau: '#94592b', habit: '#5f9e4f', motif: '#dcf5cf' },
]

function Personne({ x, y, peau, habit, motif, beneficiaire }: { x: number; y: number; peau: string; habit: string; motif: string; beneficiaire?: boolean }) {
  return (
    <g transform={`translate(${x} ${y})`}>
      {beneficiaire && <circle r="44" fill="#ffffff" opacity="0.16" />}
      {/* buste en pagne */}
      <path d="M-26 34 C-26 10 -14 2 0 2 C14 2 26 10 26 34 Z" fill={habit} />
      <path d="M-20 22 h40 M-23 30 h46" stroke={motif} strokeWidth="3" strokeLinecap="round" opacity="0.8" />
      <circle cx="-10" cy="14" r="2.4" fill={motif} />
      <circle cx="10" cy="14" r="2.4" fill={motif} />
      {/* tête et foulard */}
      <circle cy="-14" r="15" fill={peau} />
      <path d="M-16 -18 C-16 -34 16 -34 16 -18 C10 -24 -10 -24 -16 -18 Z" fill={habit} />
      <circle cx="13" cy="-28" r="5" fill={habit} />
      {beneficiaire && (
        <g transform="translate(18 -38)">
          <circle r="11" fill="#d9a441" stroke="#fff" strokeWidth="2.5" />
          <path d="M-4.5 0.5 l3 3 l6 -6.5" fill="none" stroke="#fff" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" />
        </g>
      )}
    </g>
  )
}

export function IllustrationTontine() {
  const cx = 260
  const cy = 230
  const r = 158
  const places = membres.map((m, i) => {
    const a = -Math.PI / 2 + (i * 2 * Math.PI) / membres.length
    return { ...m, x: cx + r * Math.cos(a), y: cy + r * Math.sin(a) }
  })
  return (
    <div className="relative mx-auto aspect-[52/46] w-full max-w-[520px] select-none">
      <svg viewBox="0 0 520 460" className="h-full w-full" role="img" aria-label="Des membres en cercle autour de la calebasse de la tontine">
        <defs>
          <radialGradient id="halo" cx="50%" cy="50%" r="50%">
            <stop offset="0%" stopColor="#ffffff" stopOpacity="0.22" />
            <stop offset="100%" stopColor="#ffffff" stopOpacity="0" />
          </radialGradient>
          <linearGradient id="calebasse" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#c98a3c" />
            <stop offset="100%" stopColor="#8a5523" />
          </linearGradient>
          <linearGradient id="piece" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stopColor="#ffe08a" />
            <stop offset="100%" stopColor="#d9a441" />
          </linearGradient>
          <marker id="fleche" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
            <path d="M0 0 L10 5 L0 10 z" fill="#ffffff" opacity="0.75" />
          </marker>
        </defs>

        <circle cx={cx} cy={cy} r="210" fill="url(#halo)" />
        {/* le cercle : la cagnotte tourne de membre en membre */}
        <circle cx={cx} cy={cy} r={r} fill="none" stroke="#ffffff" strokeOpacity="0.35" strokeWidth="2.5" strokeDasharray="2 10" strokeLinecap="round" />
        <path d={`M ${cx + r * Math.cos(-1.25)} ${cy + r * Math.sin(-1.25)} A ${r} ${r} 0 0 1 ${cx + r * Math.cos(-0.72)} ${cy + r * Math.sin(-0.72)}`}
          fill="none" stroke="#ffffff" strokeOpacity="0.75" strokeWidth="3" markerEnd="url(#fleche)" />

        {/* cotisations qui vont vers la calebasse */}
        {places.map((p, i) => (
          <line key={i} x1={p.x + (cx - p.x) * 0.3} y1={p.y + (cy - p.y) * 0.3} x2={p.x + (cx - p.x) * 0.62} y2={p.y + (cy - p.y) * 0.62}
            stroke="#ffffff" strokeOpacity="0.3" strokeWidth="2" strokeDasharray="4 6" />
        ))}

        {/* calebasse pleine de pièces et de billets */}
        <g transform={`translate(${cx} ${cy + 8})`}>
          <ellipse cy="46" rx="70" ry="10" fill="#000" opacity="0.18" />
          <rect x="-34" y="-46" width="58" height="30" rx="4" fill="#7fbf8e" transform="rotate(-14)" />
          <rect x="-34" y="-46" width="58" height="30" rx="4" fill="none" stroke="#e9f7ec" strokeWidth="2" transform="rotate(-14)" />
          <circle cx="-8" cy="-35" r="7" fill="none" stroke="#e9f7ec" strokeWidth="2" transform="rotate(-14)" />
          <rect x="-6" y="-50" width="58" height="30" rx="4" fill="#6aa7d8" transform="rotate(10)" />
          <rect x="-6" y="-50" width="58" height="30" rx="4" fill="none" stroke="#e6f2fc" strokeWidth="2" transform="rotate(10)" />
          {[[-28, -14], [-8, -20], [14, -16], [32, -10], [-40, -4], [0, -8], [24, -2]].map(([x, y], i) => (
            <g key={i}>
              <ellipse cx={x} cy={y + 3} rx="12" ry="5" fill="#a87420" />
              <ellipse cx={x} cy={y} rx="12" ry="5" fill="url(#piece)" />
            </g>
          ))}
          <path d="M-62 -4 C-62 40 62 40 62 -4 Z" fill="url(#calebasse)" />
          <ellipse cy="-4" rx="62" ry="12" fill="#a8692c" />
          <ellipse cy="-6" rx="56" ry="9" fill="#5e3914" opacity="0.55" />
          <path d="M-50 12 C-20 22 20 22 50 12" fill="none" stroke="#f0c27a" strokeWidth="3" opacity="0.7" />
          <path d="M-44 22 C-16 30 16 30 44 22" fill="none" stroke="#f0c27a" strokeWidth="2" opacity="0.45" />
          {[-30, -10, 10, 30].map((x) => <circle key={x} cx={x} cy="17" r="2.4" fill="#f0c27a" opacity="0.8" />)}
        </g>

        {/* pièces qui volent */}
        <g className="flotte">
          {[[150, 120], [372, 330], [118, 300]].map(([x, y], i) => (
            <g key={i} transform={`translate(${x} ${y})`}>
              <circle r="11" fill="url(#piece)" stroke="#a87420" strokeWidth="1.5" />
              <text y="4" textAnchor="middle" fontSize="11" fontWeight="700" fill="#7a5214">F</text>
            </g>
          ))}
        </g>

        {places.map((p, i) => <Personne key={i} {...p} beneficiaire={i === 1} />)}
      </svg>

      {/* cartes « notification » */}
      <div className="flotte absolute top-[6%] -left-[4%] flex items-center gap-3 rounded-2xl bg-white/95 px-4 py-3 text-[#13201a] shadow-2xl">
        <span className="grid size-9 place-items-center rounded-full bg-[#1f9d55]/15 text-[#1f9d55]"><CheckCircle2 size={20} /></span>
        <div className="text-sm leading-tight">
          <p className="font-semibold">Cotisation enregistrée</p>
          <p className="text-[#5e6b65]">Fatou · 2 000 F · tour 3</p>
        </div>
      </div>
      <div className="flotte-lente absolute -right-[2%] bottom-[8%] flex items-center gap-3 rounded-2xl bg-white/95 px-4 py-3 text-[#13201a] shadow-2xl">
        <span className="grid size-9 place-items-center rounded-full bg-[#d9a441]/20 text-[#b07d1c]"><Banknote size={20} /></span>
        <div className="text-sm leading-tight">
          <p className="font-semibold">Cagnotte versée</p>
          <p className="text-[#5e6b65]">20 000 F à Awa · tour 2</p>
        </div>
      </div>
    </div>
  )
}
