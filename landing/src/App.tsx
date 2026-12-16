import { useEffect, useState } from "react";
import { motion, useReducedMotion } from "framer-motion";
import Marquee from "react-fast-marquee";
import CountUp from "react-countup";
import {
  ArrowRight,
  ChevronDown,
  BarChart3,
  ClipboardList,
  BellRing,
  ChefHat,
  CreditCard,
  Clock3,
  Globe,
  Package,
  QrCode,
  Smartphone,
  Sparkles,
  Star,
  TrendingUp,
  UtensilsCrossed,
  Wallet,
  CheckCircle2,
  MonitorSmartphone,
  Boxes,
  AlertTriangle,
  RefreshCcw,
  UserRound,
  PieChart,
  Megaphone,
  Play,
} from "lucide-react";
import { advisorUrl, extractYoutubeId, site, startUrl } from "./config";

const fadeUp = {
  hidden: { opacity: 0, y: 28 },
  show: { opacity: 1, y: 0, transition: { duration: 0.6, ease: [0.22, 1, 0.36, 1] } },
};
const stagger = { hidden: {}, show: { transition: { staggerChildren: 0.1 } } };

function useSeen(id: string) {
  const [seen, setSeen] = useState(false);
  useEffect(() => {
    const el = document.getElementById(id);
    if (!el) return;
    const obs = new IntersectionObserver(
      ([e]) => {
        if (e.isIntersecting) {
          setSeen(true);
          obs.disconnect();
        }
      },
      { threshold: 0.25 },
    );
    obs.observe(el);
    return () => obs.disconnect();
  }, [id]);
  return seen;
}

function WhatsAppIcon({ className = "h-5 w-5" }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" fill="currentColor" className={className} aria-hidden="true">
      <path d="M20.52 3.48A11.94 11.94 0 0 0 12.02 0C5.4 0 .02 5.37.02 12c0 2.12.55 4.18 1.6 6L0 24l6.15-1.6A11.95 11.95 0 0 0 12.02 24C18.63 24 24 18.63 24 12c0-3.2-1.25-6.2-3.48-8.52ZM12.02 21.8c-1.86 0-3.68-.5-5.27-1.44l-.38-.23-3.65.95.98-3.56-.25-.37A9.77 9.77 0 0 1 2.22 12c0-5.4 4.4-9.8 9.8-9.8 2.62 0 5.08 1.02 6.93 2.87A9.74 9.74 0 0 1 21.82 12c0 5.4-4.4 9.8-9.8 9.8Zm5.37-7.34c-.3-.15-1.75-.86-2.02-.96-.27-.1-.47-.15-.66.15-.2.3-.76.96-.94 1.16-.17.2-.34.22-.64.07-.3-.15-1.24-.46-2.36-1.46-.87-.77-1.46-1.73-1.63-2.02-.17-.3-.02-.46.13-.6.13-.13.3-.35.44-.52.15-.17.2-.3.3-.5.1-.2.05-.37-.02-.52-.08-.15-.67-1.6-.91-2.2-.24-.57-.48-.5-.67-.5h-.57c-.2 0-.52.07-.79.37-.27.3-1.04 1.02-1.04 2.48 0 1.46 1.06 2.88 1.21 3.08.15.2 2.1 3.2 5.08 4.49.71.3 1.27.49 1.7.63.71.22 1.36.19 1.87.12.57-.09 1.75-.72 2-1.41.24-.7.24-1.29.17-1.41-.07-.12-.27-.2-.57-.35Z" />
    </svg>
  );
}

function PrimaryCta({ href, label, sub, className = "" }: { href: string; label: string; sub?: string; className?: string }) {
  return (
    <a href={href} target="_blank" rel="noopener noreferrer"
      className={`group inline-flex items-center gap-3 rounded-2xl bg-brand-500 px-7 py-4 font-bold text-white shadow-[0_12px_40px_-12px_rgba(249,115,22,.55)] transition hover:-translate-y-1 hover:bg-brand-600 hover:shadow-[0_20px_50px_-12px_rgba(249,115,22,.7)] ${className}`}>
      <WhatsAppIcon className="h-6 w-6" />
      <span className="text-left leading-tight">
        <span className="block text-base">{label}</span>
        {sub ? <span className="block text-xs font-semibold opacity-80">{sub}</span> : null}
      </span>
      <ArrowRight className="ml-1 h-5 w-5 transition group-hover:translate-x-1" aria-hidden />
    </a>
  );
}

function SecondaryCta({ href, label }: { href: string; label: string }) {
  return (
    <a href={href} target="_blank" rel="noopener noreferrer"
      className="inline-flex items-center gap-2 rounded-2xl border border-white/20 bg-white/5 px-7 py-4 font-semibold text-white backdrop-blur transition hover:bg-white/10 hover:-translate-y-0.5">
      {label} <ArrowRight className="h-4 w-4" aria-hidden />
    </a>
  );
}

function Eyebrow({ children, light }: { children: React.ReactNode; light?: boolean }) {
  return (
    <span className={`inline-flex items-center gap-2 rounded-full px-4 py-1.5 text-xs font-bold uppercase tracking-[0.22em] ${light ? "border border-mint-600/20 bg-mint-100 text-mint-700" : "border border-mint-400/30 bg-mint-500/10 text-mint-300"}`}>
      <Sparkles className="h-3.5 w-3.5" aria-hidden />{children}
    </span>
  );
}

function SectionTitle({ children, light }: { children: React.ReactNode; light?: boolean }) {
  return <h2 className={`mt-5 font-display text-4xl font-extrabold leading-[1.05] tracking-tight text-balance sm:text-5xl ${light ? "text-ink-900" : "text-white"}`}>{children}</h2>;
}

export function App() {
  const reduce = useReducedMotion();
  const statsSeen = useSeen("stats");
  const videoId = extractYoutubeId(site.youtubeVideoId);
  const [activeRole, setActiveRole] = useState(0);
  const [billingPeriod, setBillingPeriod] = useState<'monthly' | 'quarterly' | 'annual'>('monthly');
  const [showPlans, setShowPlans] = useState(false);
  const [lightbox, setLightbox] = useState<{src:string;alt:string}|null>(null);
  const [downloadNotice, setDownloadNotice] = useState(false);

  const roles = [
    { icon: ChefHat, name: "Cocineros", color: "from-mint-500 to-teal-600", ring: "ring-mint-400/40", text: "Reciben pedidos nuevos al instante y actualizan su estado de preparación en tiempo real." },
    { icon: UtensilsCrossed, name: "Meseros", color: "from-mint-400 to-cyan-500", ring: "ring-mint-400/40", text: "Toman pedidos, ven la distribución y el estado de las mesas, y entregan los pedidos listos sin confusiones." },
    { icon: Wallet, name: "Cajeros", color: "from-mint-400 to-teal-500", ring: "ring-emerald-400/40", text: "Gestionan facturas, cambian los estados de pago al instante y realizan el corte de caja diario de forma precisa." },
    { icon: BarChart3, name: "Administradores", color: "from-mint-400 to-teal-500", ring: "ring-mint-400/40", text: "Obtienen una visión general completa y rápida del estado general del restaurante en cualquier momento." },
  ];

  const marqueeItems = ["Restaurantes", "Cafeterías", "Bares", "Pizzerías", "Hamburgueserías", "Food trucks", "Cocinas fantasma", "Más pedidos", "Cero confusiones", "Control total"];

  return (
    <div className="min-h-screen bg-ink-950 text-stone-50">
      {/* HERO */}
      <section className="relative overflow-hidden bg-ink-950 pt-2 sm:pt-4">
        <div className="mx-auto w-full max-w-[1400px] px-0">
          <div className="overflow-hidden">
            <img
              src="/hero.jpg"
              alt="Restaurante Manía - Plataforma integral para restaurantes"
              className="-ml-6 block h-[46vh] min-h-[324px] w-auto max-w-none object-cover object-[0%_center] sm:ml-0 sm:h-auto sm:min-h-0 sm:w-full sm:max-w-full sm:object-contain sm:object-left lg:object-center"
              loading="eager"
            />
          </div>
        </div>
<div className="mx-auto flex max-w-7xl flex-col items-start gap-4 px-5 pb-10 pt-6 sm:flex-row sm:items-center sm:px-8">
          <PrimaryCta href={startUrl()} label="Nosotros subimos tu menú" sub="Empezar ahora" />
        </div>
      </section>

{/* MARQUEE */}
      <div className="border-y border-white/10 bg-ink-900/80 py-5">
        <Marquee gradient={false} speed={36} pauseOnHover>
          {marqueeItems.map((item, i) => (
            <span key={`${item}-${i}`} className="mx-6 inline-flex items-center gap-3 text-sm font-semibold uppercase tracking-[0.18em] text-stone-300">
              <span className="h-1.5 w-1.5 rounded-full bg-brand-400" aria-hidden />{item}
            </span>
          ))}
        </Marquee>
      </div>
      {/* FEATURE: WEB + QR */}
      <section className="section-pad relative overflow-hidden bg-white text-ink-950" id="funciónes">
        <div className="pointer-events-none absolute right-0 top-0 h-96 w-96 rounded-full bg-mint-100/70 blur-3xl" />
        <div className="relative mx-auto max-w-7xl">
          <motion.div initial="hidden" whileInView="show" viewport={{ once: true, margin: "-80px" }} variants={stagger} className="mx-auto max-w-3xl text-center">
            <motion.div variants={fadeUp}>
              <h2 className="font-display text-4xl font-extrabold leading-[1.05] tracking-tight text-balance text-ink-950 sm:text-5xl">
                Todo en una sola <span className="text-mint-600">plataforma.</span>
              </h2>
            </motion.div>
            <motion.p variants={fadeUp} className="mt-5 text-lg leading-relaxed text-stone-600">
              Página web, pedidos, inventario y control operativo conectados en un solo sistema.
            </motion.p>
          </motion.div>

          <div className="mt-12 grid gap-6 md:grid-cols-2 xl:grid-cols-4">
            {[
              {
                img: "/feature-web-qr.jpg",
                alt: "Restaurante con menú digital y atención al cliente",
                title: "Página web, QR y pedidos a cocina",
                desc: "Tu restaurante con página web personalizada, menú digital y código QR por mesa para que los pedidos lleguen directo a cocina.",
                icon: Globe,
              },
              {
                img: "/feature-inventario.jpg",
                alt: "Ingredientes e inventario de cocina",
                title: "Inventario con alertas de stock",
                desc: "Controla insumos con recetas por plato, descuento automático, alertas de stock y avisos de platos listos y pedidos realizados.",
                icon: Boxes,
              },
              {
                img: "/feature-perfiles.jpg",
                alt: "Equipo de restaurante trabajando",
                title: "Perfiles por cargo",
                desc: "Asigna roles con permisos y privacidad para cada función: Administrador, Cajero, Mesero y Cocinero.",
                icon: UserRound,
              },
              {
                img: "/feature-auditoria.jpg",
                alt: "Pago y control de caja en restaurante",
                title: "Auditoría de servicio en tiempo real",
                desc: "Sigue cada pedido por estado: Confirmado, Preparación, Listo, Entregado y Cobrado, con cierre de caja auditable.",
                icon: ClipboardList,
              },
            ].map((card, i) => (
              <motion.article
                key={card.title}
                initial={{ opacity: 0, y: 24 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true }}
                transition={{ duration: 0.5, delay: i * 0.08 }}
                className="group overflow-hidden rounded-[1.75rem] border border-stone-200 bg-white shadow-sm transition hover:-translate-y-1 hover:shadow-soft"
              >
                <div className={`relative overflow-hidden ${(card as any).imgWrapClass ?? 'h-56'}`}>
                  <button type="button" className="h-full w-full cursor-zoom-in" onClick={() => setLightbox({src: card.img, alt: card.alt})} aria-label={`Ampliar imagen: ${card.title}`}>
                    <img src={card.img} alt={card.alt} className={`h-full w-full transition duration-500 group-hover:scale-[1.03] ${(card as any).imgClass ?? 'object-cover'}`} loading="lazy" />
                  </button>
                  <div className="absolute inset-0 bg-gradient-to-t from-ink-950/45 via-transparent to-transparent" />
                  <div className="absolute left-4 top-4 grid h-11 w-11 place-items-center rounded-xl bg-white/90 text-ink-950 shadow">
                    <card.icon className="h-5 w-5" />
                  </div>
                </div>
                <div className="p-6">
                  <h3 className="text-xl font-extrabold leading-tight text-ink-950">{card.title}</h3>
                  <p className="mt-3 text-sm leading-relaxed text-stone-600">{card.desc}</p>
                </div>
              </motion.article>
            ))}
          </div>

        </div>
      </section>

{/* VIDEO */}
      <section className="section-pad bg-ink-950" id="demo">
        <div className="mx-auto max-w-5xl">
          <motion.div initial="hidden" whileInView="show" viewport={{ once: true }} variants={stagger} className="text-center">
            
            <motion.div variants={fadeUp}><SectionTitle>Mira <span className="text-mint-400">Restaurante Manía</span> en acción</SectionTitle></motion.div>
            <motion.p variants={fadeUp} className="mx-auto mt-5 max-w-2xl text-lg text-stone-300">
              Así se ve tu restaurante con pedidos, cocina y caja conectados.
            </motion.p>
          </motion.div>

          <motion.div initial={{ opacity: 0, y: 24 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true }} transition={{ duration: 0.6 }}
            className="mt-10 overflow-hidden rounded-[2rem] border border-white/10 bg-black shadow-soft">
            {videoId ? (
              <div className="aspect-video w-full">
                <iframe
                  className="h-full w-full"
                  src={`https://www.youtube.com/embed/${videoId}?rel=0&modestbranding=1&playsinline=1`}
                  title="Demo de Restaurante Man?a"
                  allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share; fullscreen"
                  allowFullScreen
                />
              </div>
            ) : (
              <div className="relative grid aspect-video place-items-center bg-gradient-to-br from-ink-800 via-ink-900 to-black p-8 text-center">
                <div className="pointer-events-none absolute inset-0 bg-hero-mesh opacity-70" />
                <div className="relative">
                  <div className="mx-auto grid h-20 w-20 place-items-center rounded-full bg-mint-500/20 text-mint-300 ring-1 ring-brand-400/30">
                    <Play className="ml-1 h-9 w-9 fill-current" />
                  </div>
                  <p className="mt-6 font-display text-3xl font-bold text-white">Video demo próximamente</p>
                  <p className="mx-auto mt-3 max-w-md text-stone-400">Mientras tanto, un asesor te puede mostrar la plataforma en vivo y resolver tus dudas.</p>
                </div>
              </div>
            )}
          </motion.div>
        </div>
      </section>

      {/* STATS / TRUST */}
      <section className="border-y border-white/10 bg-ink-900/60 px-5 py-16 sm:px-8" id="stats">
        <div className="mx-auto grid max-w-7xl gap-8 sm:grid-cols-2 lg:grid-cols-4">
          {[
            { end: 100, suffix: "%", label: "Personalizable a tu marca" },
            { end: 1, suffix: " QR", label: "Para pedir desde la mesa" },
            { end: 4, suffix: " roles", label: "Equipo conectado en tiempo real" },
            { end: 24, suffix: "/7", label: "Tu menú disponible para tus clientes" },
          ].map((s) => (
            <div key={s.label} className="text-center">
              <p className="font-display text-5xl font-extrabold text-mint-400">
                {statsSeen ? <CountUp end={s.end} duration={2.2} suffix={s.suffix} /> : <span>0{s.suffix}</span>}
              </p>
              <p className="mt-2 text-sm font-medium text-stone-300">{s.label}</p>
            </div>
          ))}
        </div>
      </section>

      {/* PRICING */}
      <section className="section-pad bg-white text-ink-950" id="planes">
        <div className="mx-auto max-w-7xl">
          <div className="grid gap-10 lg:grid-cols-2 lg:items-center">
            <motion.div initial={{ opacity: 0, x: -20 }} whileInView={{ opacity: 1, x: 0 }} viewport={{ once: true }} transition={{ duration: 0.6 }}
              className="relative overflow-hidden rounded-[2rem] border border-stone-200 shadow-soft">
              <img
                src="/promo-equipo.jpg"
                alt="Dueño de restaurante con su equipo de trabajo"
                className="h-full min-h-[420px] w-full object-cover"
                loading="lazy"
              />
              <div className="absolute inset-0 bg-gradient-to-t from-ink-950/55 via-transparent to-transparent" />
              <div className="absolute bottom-6 left-6 right-6">
                <span className="inline-flex rounded-full bg-white/90 px-4 py-2 text-xs font-bold uppercase tracking-[0.16em] text-ink-950 shadow">
                  Tu equipo, más organizado
                </span>
              </div>
            </motion.div>

            <motion.div initial="hidden" whileInView="show" viewport={{ once: true }} variants={stagger}>
              <motion.div variants={fadeUp}>
                <p className="text-sm font-bold uppercase tracking-[0.2em] text-mint-600">Planes y precios</p>
              </motion.div>
              <motion.h2 variants={fadeUp} className="mt-4 font-display text-4xl font-extrabold leading-[1.05] tracking-tight text-balance text-ink-950 sm:text-5xl">
                ¡Tu esfuerzo merece <span className="text-mint-600">mejores resultados!</span>
              </motion.h2>
              <motion.p variants={fadeUp} className="mt-5 text-xl font-semibold leading-snug text-ink-900">
                Haz que tu restaurante trabaje de forma más inteligente.
              </motion.p>
              <motion.p variants={fadeUp} className="mt-4 text-base leading-relaxed text-stone-600">
                Digitaliza tu negocio con tu propia página web, pedidos directos a cocina mediante códigos QR, control de inventario y herramientas para gestionar cada área de tu restaurante.
              </motion.p>
              <motion.p variants={fadeUp} className="mt-4 text-base leading-relaxed text-stone-600">
                <span className="font-semibold text-ink-950">Todo tu restaurante conectado en un solo lugar.</span> Más organización, mejor servicio y mayor control para impulsar tu rentabilidad.
              </motion.p>

              <motion.h3 variants={fadeUp} className="mt-8 font-display text-3xl font-extrabold leading-tight text-ink-950 sm:text-4xl">
               ¡Quiero mi Restaurante <span className="text-brand-500">Manía</span>!
              </motion.h3>

              <motion.div variants={fadeUp} className="mt-6 flex flex-col gap-4">
                <div className="grid gap-4 sm:max-w-[520px] sm:grid-cols-2">
                  <a href={startUrl()} target="_blank" rel="noopener noreferrer"
                    className="inline-flex min-h-[56px] items-center justify-center gap-2 rounded-2xl bg-brand-500 px-5 py-4 text-center text-base font-extrabold text-white shadow-[0_12px_40px_-12px_rgba(232,93,53,.55)] transition hover:-translate-y-0.5 hover:bg-brand-600">
                    ¡Prueba gratis
                  </a>
                  <button
                    onClick={() => setShowPlans((v) => !v)}
                    className="inline-flex min-h-[56px] items-center justify-center gap-2 rounded-2xl border border-stone-200 bg-stone-50 px-5 py-4 text-base font-extrabold text-ink-950 transition hover:bg-stone-100"
                    aria-expanded={showPlans}
                    aria-controls="planes-detalle"
                  >
                    Ver planes y precios
                    <ChevronDown className={`h-5 w-5 transition ${showPlans ? 'rotate-180' : ''}`} />
                  </button>
                </div>
              </motion.div>
            </motion.div>
          </div>

          <div className="mt-10">

            {showPlans && (
              <div id="planes-detalle" className="mt-6 rounded-[2rem] border border-stone-200 bg-white p-6 sm:p-8">
                <div className="flex justify-center">
                  <div className="inline-flex rounded-2xl border border-stone-200 bg-stone-50 p-1">
                    {([
                      { key: 'monthly', label: 'Mensual' },
                      { key: 'quarterly', label: 'Trimestral' },
                      { key: 'annual', label: 'Anual' },
                    ] as const).map((p) => (
                      <button key={p.key} onClick={() => setBillingPeriod(p.key)}
                        className={`rounded-xl px-5 py-2.5 text-sm font-bold transition ${billingPeriod === p.key ? 'bg-ink-950 text-white shadow' : 'text-stone-600 hover:text-ink-950'}`}>
                        {p.label}
                      </button>
                    ))}
                  </div>
                </div>

                <div className="mt-8 grid gap-6 lg:grid-cols-2 lg:gap-8">
                  {(() => {
                    const periodLabel = billingPeriod === 'monthly' ? '/ mes' : billingPeriod === 'quarterly' ? '/ trimestre' : '/ año';
                    const prices = {
                      basic: { monthly: 35, quarterly: 95, annual: 350 },
                      premium: { monthly: 50, quarterly: 140, annual: 500 },
                    } as const;
                    const plans = [
                      {
                        name: 'Básico',
                        price: prices.basic[billingPeriod],
                        period: periodLabel,
                        desc: 'Para vender y recibir pedidos digitales sin controlar inventario.',
                        features: [
                          'Página web del restaurante con menú digital',
                          'Pedidos por QR en mesa y pedidos online',
                          'Pedidos conectados a cocina en tiempo real',
                          'POS, mesas y estados de pedido',
                          'Caja, reportes y CRM de clientes',
                          'Usuarios y roles de trabajo',
                          'Nosotros te subimos tu men?',
                        ],
                        notIncluded: ['Sin inventario operativo (no descuenta ni repone stock)'],
                        cta: 'Elegir Básico',
                        href: startUrl(),
                        featured: false,
                      },
                      {
                        name: 'Premium',
                        price: prices.premium[billingPeriod],
                        period: periodLabel,
                        desc: 'Para tener control total de operación e inventario.',
                        features: [
                          'Todo lo del plan Básico',
                          'Inventario con descuento/reposición automática de stock',
                          'Recetas por producto e insumos',
                          'Alertas de stock bajo y productos agotados',
                          'Activación/desactivación automática de platos por disponibilidad',
                          'Registro de pérdidas y seguimiento de insumos',
                          'Acompañamiento prioritario',
                        ],
                        notIncluded: [],
                        cta: 'Elegir Premium',
                        href: startUrl(),
                        featured: true,
                      },
                    ];
                    return plans.map((plan) => (
                      <div key={plan.name}
                        className={`relative rounded-[2rem] border p-7 sm:p-8 ${plan.featured ? 'border-brand-500 bg-ink-950 text-white shadow-glow' : 'border-stone-200 bg-white text-ink-950'}`}>
                        {plan.featured ? (
                          <span className="absolute -top-3 left-7 rounded-full bg-brand-500 px-4 py-1 text-xs font-extrabold uppercase tracking-[0.16em] text-white">Recomendado</span>
                        ) : null}
                        <p className={`text-sm font-bold uppercase tracking-[0.18em] ${plan.featured ? 'text-mint-300' : 'text-mint-600'}`}>{plan.name}</p>
                        <div className="mt-4 flex items-end gap-2">
                          <span className="font-display text-5xl font-extrabold">USD ${plan.price}</span>
                          <span className={`mb-2 text-sm font-semibold ${plan.featured ? 'text-stone-300' : 'text-stone-500'}`}>{plan.period}</span>
                        </div>
                        <p className={`mt-3 text-sm leading-relaxed ${plan.featured ? 'text-stone-300' : 'text-stone-600'}`}>{plan.desc}</p>
                        <div className={`my-6 h-px ${plan.featured ? 'bg-white/10' : 'bg-stone-200'}`} />
                        <ul className="space-y-3">
                          {plan.features.map((f) => (
                            <li key={f} className="flex items-start gap-3 text-sm">
                              <CheckCircle2 className={`mt-0.5 h-4 w-4 shrink-0 ${plan.featured ? 'text-mint-300' : 'text-mint-600'}`} />
                              <span className={plan.featured ? 'text-stone-200' : 'text-stone-700'}>{f}</span>
                            </li>
                          ))}
                          {plan.notIncluded.map((f) => (
                            <li key={f} className="flex items-start gap-3 text-sm opacity-80">
                              <span className={`mt-0.5 grid h-4 w-4 shrink-0 place-items-center rounded-full text-[10px] font-bold ${plan.featured ? 'bg-white/10 text-stone-300' : 'bg-stone-100 text-stone-500'}`}>–</span>
                              <span className={plan.featured ? 'text-stone-300' : 'text-stone-500'}>{f}</span>
                            </li>
                          ))}
                        </ul>
                        <a href={plan.href} target="_blank" rel="noopener noreferrer"
                          className={`mt-8 inline-flex w-full items-center justify-center gap-2 rounded-2xl px-6 py-4 text-sm font-extrabold transition hover:-translate-y-0.5 ${plan.featured ? 'bg-brand-500 text-white shadow-[0_12px_40px_-12px_rgba(232,93,53,.45)] hover:bg-brand-600' : 'bg-ink-950 text-white hover:bg-ink-800'}`}>
                          {plan.cta} <ArrowRight className="h-4 w-4" />
                        </a>
                      </div>
                    ));
                  })()}
                </div>

                <div className="mt-8 rounded-2xl border border-stone-200 bg-stone-50 p-5 text-center">
                  <p className="text-sm text-stone-700">
                    <span className="font-bold text-ink-950">Diferencia clave:</span> el plan <span className="font-semibold">Básico</span> no maneja inventarios. El plan <span className="font-semibold">Premium</span> sí incluye inventario, alertas de stock y seguimiento de insumos.
                  </p>
                </div>
              </div>
            )}
          </div>
        </div>
      </section>

{/* APP CTA */}
      <section className="section-pad bg-ink-950">
        <div className="mx-auto max-w-4xl text-center">
          <motion.div initial="hidden" whileInView="show" viewport={{ once: true }} variants={stagger}>
            <motion.h2 variants={fadeUp} className="font-display text-4xl font-extrabold leading-[1.05] tracking-tight text-balance text-white sm:text-5xl">
              Lleva tu restaurante <span className="text-brand-500">en la mano.</span>
            </motion.h2>
            <motion.p variants={fadeUp} className="mx-auto mt-5 max-w-2xl text-lg leading-relaxed text-stone-300">
              Elige cómo quieres usar Restaurante Manía y empieza a gestionar tu negocio hoy.
            </motion.p>
            <motion.div variants={fadeUp} className="mt-10 flex flex-col items-center justify-center gap-4 sm:flex-row">
              <a href="https://firebasestorage.googleapis.com/v0/b/restaurante-mania-e47a0.firebasestorage.app/o/apk%2FSoftware-Mania.apk?alt=media&token=b0d1956f-61e5-4a66-8c0f-4a90f25f767c" target="_blank" rel="noopener noreferrer" onClick={() => { setDownloadNotice(true); window.setTimeout(() => setDownloadNotice(false), 4500); }} className="inline-flex min-h-[56px] w-full flex-col items-center justify-center rounded-2xl bg-brand-500 px-8 py-4 text-base font-extrabold text-white shadow-[0_12px_40px_-12px_rgba(232,93,53,.55)] transition hover:-translate-y-0.5 hover:bg-brand-600 sm:w-auto">
                <span>Descargar App</span>
                <span className="text-sm font-semibold opacity-90">(Recomendado)</span>
              </a>
              <a href="https://administracion-restaurante-mania.firebaseapp.com/" target="_blank" rel="noopener noreferrer" className="inline-flex min-h-[56px] w-full items-center justify-center gap-2 rounded-2xl border border-white/15 bg-white/5 px-8 py-4 text-base font-extrabold text-white transition hover:bg-white/10 sm:w-auto">
                Usar versión web
              </a>
            </motion.div>
          </motion.div>
        </div>
      </section>

      {/* FOOTER */}
      <footer className="border-t border-white/10 bg-ink-950 px-5 py-10">
        <div className="mx-auto flex max-w-7xl flex-col items-center justify-between gap-4 sm:flex-row">
          <div className="flex items-center gap-3">
            <img src="/logo.jfif" alt="Logo Restaurante Manía" className="h-10 w-10 rounded-xl object-cover ring-1 ring-white/10" />
            <span className="font-display text-lg font-bold">Restaurante <span className="text-mint-400">Manía</span></span>
          </div>
          <p className="text-sm text-stone-500">© {new Date().getFullYear()} Restaurante Manía. Todos los derechos reservados.</p>
          <a href={advisorUrl()} target="_blank" rel="noopener noreferrer" className="inline-flex items-center gap-2 text-sm font-semibold text-mint-400 hover:text-mint-300">
            <WhatsAppIcon className="h-4 w-4" /> {site.whatsappDisplay}
          </a>
        </div>
      </footer>

{/* lightbox modal */}
      {lightbox && (
        <div className="fixed inset-0 z-[60] flex items-center justify-center bg-black/85 p-4" onClick={() => setLightbox(null)} role="dialog" aria-modal="true">
          <button type="button" className="absolute right-4 top-4 rounded-full bg-white/10 px-4 py-2 text-sm font-bold text-white hover:bg-white/20" onClick={() => setLightbox(null)}>Cerrar</button>
          <img src={lightbox.src} alt={lightbox.alt} className="max-h-[90vh] w-auto max-w-[95vw] rounded-xl object-contain" onClick={(e)=>e.stopPropagation()} />
        </div>
      )}

      {/* download toast */}
      {downloadNotice && (
        <div className="fixed bottom-24 left-1/2 z-[60] w-[min(92vw,420px)] -translate-x-1/2 rounded-2xl border border-white/10 bg-ink-950/95 px-5 py-4 text-white shadow-2xl backdrop-blur">
          <p className="text-sm font-extrabold">Descarga iniciada</p>
          <p className="mt-1 text-sm text-stone-300">Revisa tu carpeta de descargas para instalar la app.</p>
        </div>
      )}

      {/* Floating WhatsApp */}
      <a href={advisorUrl()} target="_blank" rel="noopener noreferrer" aria-label="Hablar con un asesor por WhatsApp"
        className="group fixed bottom-5 right-5 z-50 flex items-center gap-3 rounded-full bg-brand-500 p-4 text-white shadow-[0_12px_40px_-8px_rgba(249,115,22,.6)] transition hover:scale-105 hover:bg-brand-600 sm:bottom-7 sm:right-7">
        <span className={`absolute inset-0 rounded-full bg-brand-500 ${reduce ? "" : "animate-pulse-glow"}`} aria-hidden />
        <WhatsAppIcon className="relative h-7 w-7" />
        <span className="relative hidden pr-1 text-sm font-extrabold sm:block">Hablar con un asesor</span>
      </a>
    </div>
  );
}
