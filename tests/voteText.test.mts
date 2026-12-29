import assert from "node:assert/strict";
import test from "node:test";
import { guideCities, guideFor } from "../server/src/lib/guide.ts";
import { langFrom, type Lang } from "../server/src/lib/pushText.ts";
import { crowdLine } from "../server/src/lib/recsEngine.ts";
import { voteIn, votesIn } from "../server/src/lib/voteText.ts";

const others: Lang[] = ["es", "pt-BR", "pt-PT", "pl"];
const said = (line: string) => others.map((l) => voteIn(line, l));

test("English stays word for word, and every guide's line is said in every other language", () => {
  const lines = new Set(guideCities().flatMap((c) => guideFor(c).map((g) => g.line)));
  assert.ok(lines.size > 100);
  for (const line of lines) {
    assert.equal(voteIn(line, "en"), line);
    for (const l of others) {
      const t = voteIn(line, l);
      assert.notEqual(t, line, `${l}: ${line}`);
      // A list keeps its own name; everything around it is translated.
      assert.ok(!/\bstars?\b|\bGuide\b|more list|\bguide\b|^On |^No\. |top mark|undefined/.test(t), `${l}: ${t}`);
    }
  }
});

test("votes from friends, Chili and Google", () => {
  assert.deepEqual(said("Maya would go back"), ["Maya volvería", "Maya voltaria", "Maya voltava lá", "Maya chętnie tu wróci"]);
  assert.equal(voteIn("Maya had the ramen and loved it there", "es"), "Maya pidió ramen y le encantó");
  assert.equal(voteIn("Loved by 3 people on Chili", "pl"), "Uwielbiane w Chili przez 3 osoby");
  assert.equal(voteIn("Loved by 12 people on Chili", "pl"), "Uwielbiane w Chili przez 12 osób");
  assert.equal(voteIn("Maya and 1 more friend loved it", "pt-BR"), "Maya e mais uma pessoa amiga amaram");
  const g = crowdLine(4.7, 12300)!;
  assert.match(voteIn(g, "es"), /^4,7 en Google, según 12.300 personas$/);
  assert.match(voteIn(`Comes up for tiramisu. ${g}`, "pt-PT"), /^Aparece na pesquisa por tiramisu\. 4,7 no Google/);
  for (const s of ["Maya and 4 more friends loved it", "Maya is obsessed with it", "Maya and 1 more friend loved it", g]) for (const t of said(s)) assert.notEqual(t, s);
  assert.deepEqual(said("Something new"), Array(4).fill("Something new"));
});

test("a star is said outright, whatever the language", () => {
  const spots = [{ votes: [{ kind: "guide", line: "Two MICHELIN stars, Italy 2027, and 1 more list" }] }, { votes: [{ kind: "guide", line: "A Chili pick" }] }];
  const out = votesIn(spots, langFrom("pl-PL,pl;q=0.9"));
  assert.deepEqual(out.map((s) => s.starred), [true, false]);
  assert.equal(out[0].votes[0].line, "Dwie gwiazdki MICHELIN, Włochy 2027 i jeszcze 1 lista");
});
