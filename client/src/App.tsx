import { lazy, Suspense, useEffect, useState } from "react";
import { Link, NavLink, Route, Routes, useLocation } from "react-router-dom";
import { AuthProvider, useAuth } from "./lib/auth";
import { AppIcon } from "./components/AppIcon";
import AuthModal from "./components/AuthModal";
import Discover from "./pages/Discover";
const Home = lazy(() => import("./pages/Home"));
const Passport = lazy(() => import("./pages/Passport"));
import { ContactPage, NotFoundPage, PrivacyPage, TermsPage } from "./pages/StaticPages";

const SpotDetail = lazy(() => import("./pages/SpotDetail"));
const Locker = lazy(() => import("./pages/Locker"));
const Profile = lazy(() => import("./pages/Profile"));

function Header({ onSignIn }: { onSignIn: () => void }) {
  const { user } = useAuth();
  return <header className="guide-header"><div>
    <Link className="wordmark" to="/"><span className="brand-sign"><AppIcon name="restaurant" size={19} /></span>YourNextSpot</Link>
    <nav aria-label="Main navigation"><NavLink end to="/"><AppIcon name="discover" size={18} />Discover</NavLink><NavLink to="/explore"><AppIcon name="atlas" size={18} />Atlas</NavLink><NavLink to="/passport"><AppIcon name="passport" size={18} />Passport</NavLink>
      {user && <NavLink to="/locker"><AppIcon name="locker" size={18} />Locker</NavLink>}</nav>
    {user ? <Link className="account-link" to="/profile">Account</Link> : <button onClick={onSignIn} className="account-link">Sign in</button>}
  </div></header>;
}

function RoutePosition() {
  const location = useLocation();
  useEffect(() => {
    let observer: MutationObserver | undefined;
    const frame = window.requestAnimationFrame(() => {
      if (location.hash) {
        const jump = () => {
          const target = document.getElementById(location.hash.slice(1));
          if (target) { target.scrollIntoView(); observer?.disconnect(); }
          return Boolean(target);
        };
        if (!jump()) {
          observer = new MutationObserver(jump);
          observer.observe(document.body, { subtree: true, childList: true });
        }
      }
      else window.scrollTo({ top: 0 });
    });
    return () => { window.cancelAnimationFrame(frame); observer?.disconnect(); };
  }, [location.pathname, location.hash]);
  return null;
}

function Shell() {
  const [authOpen, setAuthOpen] = useState(false);
  const { user } = useAuth();
  return (
    <div className="min-h-full overflow-hidden">
      <a href="#main-content" className="skip-link">Skip to content</a>
      <RoutePosition />
      <Header onSignIn={() => setAuthOpen(true)} />
      <div id="main-content" tabIndex={-1}>
        <Suspense fallback={<div className="mx-auto max-w-6xl px-5 py-20"><div className="h-72 animate-pulse rounded-3xl bg-white/[0.04]" /></div>}>
          <Routes>
            <Route path="/" element={window.location.hash === "#atlas" ? <Home onSignIn={() => setAuthOpen(true)} /> : <Discover />} />
            <Route path="/explore" element={<Home onSignIn={() => setAuthOpen(true)} />} />
            <Route path="/passport" element={<Passport key={user?.id ?? "device"} />} />
            <Route path="/spot/:slug" element={<SpotDetail onSignIn={() => setAuthOpen(true)} />} />
            <Route path="/locker" element={<Locker onSignIn={() => setAuthOpen(true)} />} />
            <Route path="/locker/:id" element={<Locker onSignIn={() => setAuthOpen(true)} />} />
            <Route path="/profile" element={<Profile onSignIn={() => setAuthOpen(true)} />} />
            <Route path="/privacy" element={<PrivacyPage />} />
            <Route path="/terms" element={<TermsPage />} />
            <Route path="/contact" element={<ContactPage />} />
            <Route path="*" element={<NotFoundPage />} />
          </Routes>
        </Suspense>
      </div>
      <footer className="mx-auto flex max-w-7xl flex-wrap items-center justify-center gap-3 px-4 pb-8 text-xs text-mist-500 sm:px-5">
        <span>YourNextSpot</span>
        <span>·</span>
        <Link to="/privacy" className="hover:text-mist-200">Privacy</Link>
        <span>·</span>
        <Link to="/terms" className="hover:text-mist-200">Terms</Link>
        <span>·</span>
        <Link to="/contact" className="hover:text-mist-200">Report info</Link>
        {user && (
          <>
            <span>·</span>
            <Link to="/profile" className="hover:text-mist-200">Profile</Link>
          </>
        )}
      </footer>
      {authOpen && <AuthModal onClose={() => setAuthOpen(false)} />}
    </div>
  );
}

export default function App() {
  return (
    <AuthProvider>
      <Shell />
    </AuthProvider>
  );
}
