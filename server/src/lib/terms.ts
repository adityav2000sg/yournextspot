/**
 * Chili's own terms, at /terms. They go up only once Boss has read them and the app that does what they say is out:
 * TERMS_FROM in Railway is the date the page shows ("2 January 2027"). Until it's set, /terms opens Apple's standard licence,
 * so the app can link here already.
 */
export const APPLE_LICENCE = "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/";
export const termsFrom = (): string | null => process.env.TERMS_FROM?.trim() || null;

/** `to` is where to write to us, already a link. */
export const termsBody = (to: string) => `<p>Chili is where you keep the restaurants, cafés and bars you've been to, and share them with friends if you want to. By using it, you agree to what's on this page. Chili is run by Aditya Vaidya. You can write to us at ${to}.</p>
<h2>Who can use Chili</h2>
<p>You need to be at least 13. If the law where you live says you need a parent's or guardian's permission to use an app like this, ask them first. Your account is yours alone, so don't use somebody else's name or photo to pretend to be them.</p>
<h2>What's yours</h2>
<p>Everything you log, write and photograph stays yours. You let us store it and show it to the people you choose, only so that Chili can work. You can download it or delete your account at any time, in Profile.</p>
<p>Only add photos and words you have the right to share.</p>
<h2>What isn't allowed</h2>
<p>Don't use Chili to:</p>
<ul>
<li>do or plan anything illegal</li>
<li>share anything sexual about anyone under 18, or try to get close to a child in order to harm them</li>
<li>threaten, bully, stalk or control somebody, or watch where they go</li>
<li>attack people for their race, religion, sex, sexuality, gender identity, disability or where they're from</li>
<li>share private or intimate pictures of somebody without their yes, or send anybody sexual pictures they didn't ask for</li>
<li>encourage suicide, self-harm or an eating disorder</li>
<li>support terrorism</li>
<li>sell drugs, weapons or people's services for sex</li>
<li>trick people out of money, or post ratings somebody paid you for without saying so</li>
<li>send spam, copy Chili's data in bulk, or try to break it</li>
</ul>
<h2>How we protect people</h2>
<ul>
<li><b>Only friends can write to you.</b> A chat can only happen between two people who have both said yes to being friends, and there are no pictures in chats. You can change a message for 15 minutes, or take it back at any time. Your friend sees when you've read something, unless you turn that off.</li>
<li><b>You choose who sees what.</b> You can keep a visit to yourself, hide all your visits, or mute or block anybody. If you block someone, neither of you sees the other.</li>
<li><b>A word filter</b> checks comments, messages and the names of crews and shared lists as you send them. It compares them with a list of slurs and abusive phrases, and refuses the ones that match. It can't understand meaning, so it misses some things and sometimes stops harmless ones. If it stops something it shouldn't, write to us.</li>
<li><b>Reports go to a person.</b> We remove illegal content quickly once we know about it, and look first at anything that could put a child or somebody's life at risk.</li>
<li><b>Children.</b> We remove anything that sexually exploits a child and ban the account. Where the law asks us to, or somebody may be in danger, we tell the authorities.</li>
<li><b>Terrorism.</b> We remove accounts run by or for a terrorist organisation banned in the UK, and content that supports one.</li>
<li><b>Harmful but legal things</b>, such as posts about self-harm or bullying, are removed when we find them, because people under 18 may use Chili.</li>
</ul>
<h2>How to report something</h2>
<p>Press and hold a visit, comment or message and choose Report. For a person, open their profile, tap the three dots and choose Report. If you think it breaks the law, choose "This is illegal". You can also email us, with or without an account.</p>
<p>We never tell anybody who reported them. The person at Chili who deals with reports can see who sent each one. A post or comment you report is hidden from everyone but the person who wrote it straight away, and a person looks at every report within 24 to 48 hours. If they decide it's fine, it comes back.</p>
<p>If somebody is in danger right now, call the emergency services first.</p>
<h2>What happens next</h2>
<p>If something breaks these rules, we can delete it, ban the account, or both. We do what fits: one rude comment is usually removed, while a threat or anything that harms a child means a ban straight away.</p>
<p>A banned account can't be seen by anybody, can't see its friends, and can't write to or share with anyone. The person keeps their own places. They can still log, download everything, and delete their account.</p>
<p>We tell you in the app what we removed and why. We leave that out only when telling you could put somebody at risk or get in the way of the police.</p>
<h2>If you think we got it wrong</h2>
<p>Write to us and say why. A person looks at it again and writes back within 7 days. If we were wrong about a ban, we lift it and everything is as it was. If we were wrong about something we deleted, we say so. We can't bring a deleted comment, message or visit back yet, so you'd need to add it again.</p>
<p>You can also write to us if you think we don't follow these terms, or that we didn't act on your report. In the UK, you can go to court if we take down something of yours, or ban you, in a way that breaks these terms.</p>
<h2>Reports we keep</h2>
<p>A report stays after an account is deleted, so that something harmful isn't forgotten. It doesn't keep the name of the person who made it. What they wrote on it is deleted once we've dealt with it. One year after we've dealt with it, the whole report is deleted.</p>
<h2>Chili Pro</h2>
<p>Chili Pro is optional. The app shows the price and any free time before you buy. Apple takes the payment, and a subscription renews until you cancel it in your Apple account, at least 24 hours before it ends. Apple handles refunds. If you stop, everything you've logged stays.</p>
<h2>Places, bookings and bills</h2>
<p>Picks, opening times and menus can be out of date, so check with the place, above all about allergies. When Chili opens a booking page, you're booking with the place or its booking company, not with us. A bill split is only a sum. Chili doesn't move any money.</p>
<h2>When things go wrong</h2>
<p>We work to keep Chili running and your places safe, but we can't promise it will never stop or make a mistake. Nothing on this page takes away rights the law gives you.</p>
<h2>Changes</h2>
<p>If we change something that matters, we tell you in the app before it starts. If you don't agree, you can download your places and delete your account.</p>`;
