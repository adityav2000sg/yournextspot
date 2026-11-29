import { useCallback, useEffect, useState } from "react";
import { api } from "../api";
import { useAuth } from "./auth";
import { deviceVisits } from "./devicePassport";
import { type Stamp } from "./passport";
import { staticSpots } from "./staticCatalog";

export function usePassport() {
  const { user, loading: checking } = useAuth();
  const owner = user?.id ?? "device";
  const [revision, setRevision] = useState(0);
  const [state, setState] = useState<{
    owner: string;
    visits: Stamp[];
    issue: string;
  }>({ owner: "", visits: [], issue: "" });
  const refresh = useCallback(() => setRevision((v) => v + 1), []);
  useEffect(() => {
    if (checking) return;
    let active = true;
    const request = user
      ? api.allVisits().then(({ visits }) =>
          visits.flatMap((visit) => {
            if (!visit.spot) return [];
            const category =
              visit.spot.category ??
              staticSpots.find((s) => s.slug === visit.spot?.slug)?.category;
            return category
              ? [{ ...visit, spot: { ...visit.spot, category } }]
              : [];
          }),
        )
      : deviceVisits();
    request
      .then((visits) => {
        if (active) setState({ owner, visits, issue: "" });
      })
      .catch(() => {
        if (active)
          setState((prev) => ({
            owner,
            visits: prev.owner === owner ? prev.visits : [],
            issue: "Your passport could not be loaded.",
          }));
      });
    const focus = () => refresh();
    window.addEventListener("focus", focus);
    return () => {
      active = false;
      window.removeEventListener("focus", focus);
    };
  }, [owner, checking, revision, refresh, user]);
  return {
    user,
    owner,
    visits: !checking && state.owner === owner ? state.visits : [],
    loading: checking || state.owner !== owner,
    error: state.owner === owner ? state.issue : "",
    refresh,
  };
}
