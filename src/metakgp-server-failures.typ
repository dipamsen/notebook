#import "../template.typ": blog-post, callout, canvas, colored, diagram, frame, hscroll, pick, shell, terminal, theme
#import "@preview/cetz:0.4.0"

#show: blog-post.with(
  title: "Errno 24: Too many open files",
  date: datetime(day: 15, month: 12, year: 2026),
  description: "Debugging an intermittent server failure. Or, a tour of metaKGP's server infrastructure.",
)

#let format-tracing(line) = {
  show regex("^\d{2}:\d{2}:\d{2}\.\d+Z"): it => colored(rgb("#7e899b"), it)
  show regex("\bTRACE\b"): it => colored(rgb("#c586d6"), it)
  show regex("\bDEBUG\b"): it => colored(rgb("#6ea8fe"), it)
  show regex("\bINFO\b"): it => colored(rgb("#5fd89c"), it)
  show regex("\bWARN\b"): it => colored(rgb("#e5c07b"), it)
  show regex("\bERROR\b"): it => colored(rgb("#f47284"), it)
  show regex("\brequest\{"): it => [#strong[request]\{]
  show regex("\b[a-z_]+(?:::[a-z_]+)+:"): it => colored(rgb("#8892a4"), it)
  show regex("(^|[ {])[a-z_]+="): it => {
    let s = it.text
    let first = s.first()
    if first == " " or first == "{" {
      [#first#emph(s.slice(1, -1))=]
    } else {
      [#emph(s.slice(0, -1))=]
    }
  }
  line
}

#let format-nginx(line) = {
  // Error-log timestamps, worker PID & connection id
  show regex("^\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2}"): it => colored(rgb("#7e899b"), it)
  show regex("\b\d+#\d+: \*\d+"): it => colored(rgb("#7e899b"), it)
  // Access-log leading IPv4/IPv6 and bracketed timestamp
  show regex("^\d+\.\d+\.\d+\.\d+"): it => colored(rgb("#7e899b"), it)
  show regex("^[0-9a-f]+:[0-9a-f:]+"): it => colored(rgb("#7e899b"), it)
  show regex("\[\d{2}/[A-Za-z]{3}/\d{4}:\d{2}:\d{2}:\d{2} [+-]\d{4}\]"): it => colored(rgb("#7e899b"), it)
  // Severity tags
  show regex("\[(error|crit|alert|emerg)\]"): it => strong(colored(rgb("#f47284"), it))
  show regex("\[warn\]"): it => strong(colored(rgb("#e5c07b"), it))
  show regex("\[(info|notice)\]"): it => colored(rgb("#6ea8fe"), it)
  // Errno parentheticals like (110: Connection timed out) or (24: Too many open files)
  show regex("\(\d+: [^)]+\)"): it => strong(colored(rgb("#f47284"), it))
  // Structured error-log keys
  show regex(", (client|server|request|subrequest|upstream|host|referrer):"): it => {
    [, #emph(colored(rgb("#8892a4"), it.text.slice(2)))]
  }
  // HTTP status codes right after HTTP/1.x"
  show regex("HTTP/1\.[01]\" [13]\d\d "): it => [HTTP/#it.text.slice(5, 9) #strong(colored(rgb("#6ea8fe"), it.text.slice(10, 13))) ]
  show regex("HTTP/1\.[01]\" 2\d\d "): it => [HTTP/#it.text.slice(5, 9) #strong(colored(rgb("#5fd89c"), it.text.slice(10, 13))) ]
  show regex("HTTP/1\.[01]\" 4\d\d "): it => [HTTP/#it.text.slice(5, 9) #strong(colored(rgb("#e5c07b"), it.text.slice(10, 13))) ]
  show regex("HTTP/1\.[01]\" 5\d\d "): it => [HTTP/#it.text.slice(5, 9) #strong(colored(rgb("#f47284"), it.text.slice(10, 13))) ]
  line
}

#let tracing-log = terminal.with(format: format-tracing)
#let nginx-log = terminal.with(format: format-nginx)

Recently, I have been noticing _(and also getting many reports)_ that when I open #link("https://qp.metakgp.org")[IQPS], occasionally, the search fails with _"Error fetching data. Please try again later."_ Curiously though, after trying again for a few times (as the hardcoded error message helpfully suggested), everything would be working properly, in under a minute! And this happened every single time. I have even told many people to just 'refresh a few times', whenever they faced this issue. Now that I have nothing else to do, it is time to finally figure out what is going on. 


#figure(image("media/metakgp/iqps-error.png"), caption: [The famed error on IQPS])


= Start of the trail

First things first: Let's press F12 and open the Console tab to see what the actual error is.

#figure(image("media/metakgp/cors-error.png"), caption: [CORS Errors on the DevTools Console])

Alright, we see the search request that was made to the backend (`iqps-server.metakgp.org`) has been blocked due to something called CORS. For more details on this failed request, let's take a look at the network tab.

#figure(image("media/metakgp/network-tab.png"), caption: [The failed request on the Network tab])

So the highlighted request is the one that failed. It is a `GET` request to the `search` endpoint on the backend (`iqps-server.metakgp.org`). We can see a #emoji.prohibited symbol indicating that the request was blocked. When seeing more details about this request, we can see *Status: 500* which stands for *Internal Server Error*. A 5xx #link("https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Status")[status code] indicates that an error occurred on the server which it could not handle properly.

#callout[
  *CORS Error?*

  So actually, here two separate things are happening. First, the request failed on the server with a 500 status code. Second, the browser is also blocking this request from being accessed by the frontend site due to #link("https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/CORS")[CORS]. Browsers block any requests that the client makes to a server that is on a different domain than its own (called 'cross-origin' requests). In this case, the client (frontend) at `qp.metakgp.org` can't make requests to the backend at `iqps-server.metakgp.org`, unless the server opts in by setting a header called `Access-Control-Allow-Origin`. Normally, IQPS adds this header so that the frontend can use its responses, but in this case the error page that came back didn't have it, so the browser blocked the request, reporting a CORS issue.
]

We can even view what the server returned for this request from the DevTools:

#figure(image("media/metakgp/500-body.png"), caption: [The response body of the 500 error]) <500>

= Onto the Server

So we know something went wrong on the server. But what? This is what *logs* are for. We can head over to the server where the IQPS backend runs (which I very conveniently happen to have access to), and view the logs around the time when I faced this error. The IQPS server logs have information about every request, where it came from, whether it succeeded or not, and many more things. 

This is what a log for a successful call to `/search` looks like:

#tracing-log(title: "docker logs iqps-backend")[```
19:23:02.055254Z TRACE axum::serve: connection 172.19.0.4:36676 accepted
19:23:02.055638Z DEBUG request{method=GET uri=/search?query=compilers version=HTTP/1.0}: tower_http::trace::on_request: started processing request
19:23:02.815887Z DEBUG request{method=GET uri=/search?query=compilers version=HTTP/1.0}: sqlx::query: summary="WITH filtered AS ( …" rows_affected=36 rows_returned=36 elapsed=758.350236ms elapsed_secs=0.758350236
19:23:02.816764Z  INFO request{method=GET uri=/search?query=compilers version=HTTP/1.0}: tower_http::trace::on_response: finished processing request latency=760 ms status=200
```]

These logs show that the client made the request which the server started processing, the server made a database call which returned 36 results, and finally the server returned these results, thus finishing the request with a _200 OK_ status code.

We want to find the log corresponding to our failed run. We know that it resulted in a 500 status code, so we can search through the logs for this specific line, and near it, there presumably will be details about the error that happened.

#shell[```
$ docker logs iqps-backend 2>&1 | grep -c 'status=5' # count the occurrences of 5xx status codes in the logs
0
```]


Huh, that's weird. We definitely received a 500 response from the server, but IQPS seems to have never logged any 500 response. How is this possible? This seems to suggest that our request never made it to the IQPS server in the first place, but failed somewhere even before?

To continue our trail, we need to discuss how metaKGP's infrastructure is set up in the first place.

= Under one roof

MetaKGP has #link("https://metakgp.org/#/projects")[many projects]. IQPS is just the most popular one, but there are other projects too which need a backend server hosted somewhere. There's IQPS's Rust backend, there is the #link("https://wiki.metakgp.org/")[metaKGP Wiki]'s PHP engine (#link("https://www.mediawiki.org/wiki/MediaWiki")[MediaWiki]), there is #link("https://naarad.metakgp.org/")[Naarad]'s background notification server, and many more things that need to run somewhere, so that all these metaKGP services stay alive. All these services run on a #link("https://wiki.metakgp.org/w/Metakgp:SysAdmin")[single machine] with 1 vCPU and 2GB RAM.

For isolation and runtime management purposes, each of these services runs as isolated *Docker containers* on this machine. A Docker container holds a service packaged with its dependencies. Containers share the machine's CPU, memory and kernel. Containers can also communicate with each other via Docker networks.

#let service-box(name, sub: none, icon: none, accent: none) = block(
  width: 100%,
  radius: 4pt,
  inset: (x: 11pt, y: 8.5pt),
  fill: theme.surface,
  stroke: 0.8pt + if accent != none { accent } else { theme.border },
  grid(
    columns: if icon != none { (auto, 1fr) } else { (1fr,) },
    column-gutter: 10pt,
    align: horizon,
    ..if icon != none { (icon,) } else { () },
    stack(
      spacing: 4pt,
      text(weight: 600, size: 0.92em, fill: theme.fg, name),
      if sub != none { text(size: 0.72em, font: "DejaVu Sans Mono", fill: theme.muted, sub) },
    ),
  ),
)

#figure(
  frame(block(width: 245pt, {
    align(right, text(size: 0.76em, fill: theme.muted)[1 vCPU | 2 GB RAM])
    v(-3mm)
    block(
      width: 100%,
      radius: 5pt,
      inset: 14pt,
      fill: none,
      stroke: (paint: pick(rgb("#363e4d"), luma(160)), thickness: 0.9pt, dash: (4pt, 3pt)),
      stack(
        spacing: 8pt,
        service-box(
          "IQPS Backend",
          sub: "iqps-backend",
          icon: image(pick("media/metakgp/logos/rust-light.png", "media/metakgp/logos/rust-dark.png"), height: 20pt),
        ),
        service-box(
          "MetaKGP Wiki",
          sub: "wiki",
          icon: image("media/metakgp/logos/mediawiki.png", height: 20pt),
        ),
        service-box(
          "Naarad",
          sub: "naarad",
          icon: box(clip: true, radius: 4pt, image("media/metakgp/logos/naarad.png", height: 20pt)),
        ),
        align(center, stack(spacing: 4pt, ..range(3).map(_ => circle(radius: 1.2pt, fill: theme.muted)))),
      ),
    )
  })),
  caption: [Services running as Docker containers on the machine],
)

But, there is the routing problem: If all of these services run on one machine, then both `wiki.metakgp.org` and `iqps-server.metakgp.org` will resolve to this one machine. We can't route all HTTP traffic on this machine to, say, the Rust server (`iqps-backend`), because it can't handle wiki requests. So we need something to route the traffic to the correct service depending on the host name in the request. This is what #link("https://nginx.org/")[Nginx] is for.

= The receptionist

*Nginx* is a web server which is widely used as a reverse proxy. It sits at the front door of the machine, receives all HTTP/S requests on that server, and forwards the request to the corresponding backend container. `metaploy` is the name of the container running our Nginx-based reverse proxy that routes every request to the right service.

#figure(
  canvas(length: 0.88cm, {
    import cetz.draw: *
    let line-col = pick(rgb("#6e7a8c"), luma(100))
    let host-stroke = (paint: pick(rgb("#363e4d"), luma(160)), thickness: 0.9pt, dash: (4pt, 3pt))
    let card-w = 182pt

    // Server host boundary (dashed outline, no card fill)
    rect((0, 0), (16.2, 7.8), radius: 0.18, fill: none, stroke: host-stroke)

    // Incoming traffic
    line((-1.6, 4.0), (0.62, 4.0), stroke: 0.85pt + line-col, mark: (end: "stealth", fill: line-col))
    content((-0.85, 4.38), text(size: 0.74em, fill: theme.muted)[requests])

    // metaploy (nginx reverse proxy)
    rect(
      (0.7, 0.65),
      (3.4, 7.15),
      radius: 0.14,
      fill: theme.surface,
      stroke: 0.9pt + pick(rgb("#4a5568"), luma(120)),
    )
    content((2.05, 6.4), text(weight: 800, tracking: 0.06em, size: 0.95em, fill: rgb("#00b140"))[NGINX])
    content(
      (2.05, 4.0),
      stack(
        spacing: 4pt,
        align(center, text(weight: 600, font: "DejaVu Sans Mono", size: 0.9em, fill: theme.fg)[metaploy]),
        align(center, text(size: 0.7em, fill: theme.muted)[reverse proxy]),
      ),
    )

    // Routing arrows labeled by hostname
    let route(y-end, host) = {
      if y-end == 4.0 {
        line((3.4, 4.0), (8.25, 4.0), stroke: 0.85pt + line-col, mark: (end: "stealth", fill: line-col))
      } else {
        bezier((3.4, 4.0), (4.5, y-end), (4.05, 4.0), (3.95, y-end), stroke: 0.85pt + line-col)
        line((4.5, y-end), (8.25, y-end), stroke: 0.85pt + line-col, mark: (end: "stealth", fill: line-col))
      }
      content(
        (6.35, y-end + 0.34),
        text(size: 0.66em, font: "DejaVu Sans Mono", fill: theme.muted, host),
      )
    }
    translate((0, 0.5))

    route(6.05, "iqps-server.metakgp.org" + h(1em))
    route(4.0, "wiki.metakgp.org")
    route(1.95, "naarad.metakgp.org")

    // Service containers
    content(
      (8.4, 6.05),
      anchor: "west",
      box(
        width: card-w,
        service-box(
          "IQPS Backend",
          sub: "iqps-backend",
          icon: image(pick("media/metakgp/logos/rust-light.png", "media/metakgp/logos/rust-dark.png"), height: 20pt),
        ),
      ),
    )
    content(
      (8.4, 4.0),
      anchor: "west",
      box(
        width: card-w,
        service-box(
          "MetaKGP Wiki",
          sub: "wiki",
          icon: image("media/metakgp/logos/mediawiki.png", height: 20pt),
        ),
      ),
    )
    content(
      (8.4, 1.95),
      anchor: "west",
      box(
        width: card-w,
        service-box(
          "Naarad",
          sub: "naarad",
          icon: box(clip: true, radius: 4pt, image("media/metakgp/logos/naarad.png", height: 20pt)),
        ),
      ),
    )

    translate((0, -0.2))

    // Ellipsis dots
    for y in (0.92, 0.67, 0.42) {
      circle((11.9, y), radius: 0.042, fill: theme.muted, stroke: none)
    }
  }),
  caption: [`metaploy` (Nginx) routing incoming requests by hostname to the corresponding Docker container],
)

#callout[
  *Why a _reverse_ proxy?*

  In networking lingo, a *proxy* is just a middleman which handles communication between two machines. A _forward proxy_ sits in front of a client, intercepts any outbound calls and forwards them to the destination. On the other hand, a _reverse proxy_ like `metaploy` sits in front of one or more servers, handles all incoming requests and routes them to the proper server. Other than routing, a reverse proxy also often handles *load balancing*, *security and rate limiting*, *SSL/TLS handling* and *caching and compression*.
]

Going back to our trail, recall that we got back a 500 response from IQPS, yet the IQPS logs didn't show us any error for the same. But we know something errored and we got a 500 response. The request must have reached `metaploy`, so its logs probably will have some information about this.

= Into the jungle

Let's explore the `metaploy` logs. The following is the snapshot of the live logs as I am writing (the IP addresses are masked).

#nginx-log(title: "docker logs metaploy --tail")[```
2026/12/13 14:40:45 [info] epoll_wait() reported that client prematurely closed connection, so upstream connection is closed too while sending request to upstream, client: 2001:db8::a1, server: wiki.metakgp.org, request: "GET /api.php?action=webapp-manifest HTTP/1.1", upstream: "http://172.19.0.3:80/api.php?…", host: "wiki.metakgp.org"
2001:db8::a1 - - [13/Dec/2026:14:40:45 +0530] "GET /api.php?action=webapp-manifest HTTP/1.1" 499 0 "https://wiki.metakgp.org/…" "Mozilla/5.0 …"
203.0.113.7 - - [13/Dec/2026:14:40:45 +0530] "GET /index.php?returnto=Main+Page&…&title=Special%3ACreateAccount HTTP/1.1" 200 6400 "https://wiki.metakgp.org" "Mozilla/5.0 …"
2001:db8::b2 - - [13/Dec/2026:14:40:46 +0530] "GET /search?query=ai60003&exam=midsem%2Cendsem%2Cct HTTP/1.1" 200 1008 "https://qp.metakgp.org/" "Mozilla/5.0 …"
198.51.100.4 - - [13/Dec/2026:14:40:47 +0530] "GET /boaform/adminformLogout//boaform/admin/login.asp HTTP/1.0" 444 0 "-" "Mozilla/5.0"
2001:db8::c3 - - [13/Dec/2026:14:40:47 +0530] "GET /kgp-mftp/cdc_alerts,ntfy-cdc/json?since=none HTTP/1.1" 302 138 "-" "ntfy/1.25.2 (play; Android 15)"
192.0.2.18 - - [13/Dec/2026:14:40:48 +0530] "GET /index.php?diff=prev&diffonly=1&oldid=36816 HTTP/1.1" 200 8591 "-" "Mozilla/5.0 …"
2001:db8::d4 - <user> [13/Dec/2026:14:40:48 +0530] "GET /kgp-mftp/ws?since=… HTTP/1.1" 101 90 "-" "ntfy/1.25.2 (play; Android 14)"
2026/12/13 14:40:49 [info] epoll_wait() reported that client prematurely closed connection, so upstream connection is closed too while reading upstream, client: 2001:db8::e5, server: naarad.metakgp.org, request: "GET /kgp-mftp,kgp-mftp-placement,kgp-mftp-ppo/json?since=… HTTP/1.1", upstream: "http://172.19.0.6:8000/…", host: "naarad.metakgp.org"
203.0.113.52 - <user> [13/Dec/2026:14:40:50 +0530] "GET /kgp-mftp/json?since=… HTTP/1.1" 499 0 "-" "ntfy/1.25.2 (play; Android 16)"
198.51.100.77 - - [13/Dec/2026:14:40:50 +0530] "GET /index.php?diff=next&oldid=27567 HTTP/1.1" 200 9259 "-" "Mozilla/5.0 …"
2001:db8::f6 - - [13/Dec/2026:14:40:51 +0530] "GET /index.php?title=…&oldid=239767&mobileaction=toggle_view_mobile HTTP/1.1" 499 0 "-" "… (compatible; meta-webindexer/1.1)"
2001:db8::b2 - - [13/Dec/2026:14:40:51 +0530] "OPTIONS /search?query=ai60003&exam=midsem%2Cendsem%2Cct HTTP/1.1" 200 0 "https://qp.metakgp.org/" "Mozilla/5.0 …"
2001:db8::b2 - - [13/Dec/2026:14:40:51 +0530] "GET /stats HTTP/1.1" 200 103 "https://qp.metakgp.org/" "Mozilla/5.0 …"
```]

Woah... lots of things happening. Just by a glance, I can see some wiki requests going on, maybe some Naarad connections here and there too. If you look very closely, you will also find Meta AI's crawler looking around the Wiki!

Actually, if I `--follow` the logs, they arrive pretty rapidly. We can even measure it:

#shell[```
$ docker logs --since 1m metaploy 2>&1 | wc -l # count log lines in last minute
367
```]

Yeah, so it seems like quite a lot is happening on the 1 vCPU box. Anyways, let's return to what we came here for: we need to find out the logs near when our IQPS request returned 500. We are looking to find the cause of that server error in these logs.

So, I can do some terminal magic to get the logs around the exact time I got that error in the browser. In particular, the last two log lines below show that exact request which failed with a 500 status code.

#nginx-log(error: (6, 7), title: "docker logs --since 2026-12-12T20:32:01+05:30 --until 2026-12-12T20:32:06+05:30 metaploy")[```
2026/12/12 20:32:01 [alert] socket() failed (24: Too many open files) while connecting to upstream, client: 203.0.113.7, server: wiki.metakgp.org, request: "GET /w/Main_Page HTTP/1.1", upstream: "http://172.19.0.3:80/w/Main_Page"
2026/12/12 20:32:01 [crit] accept4() failed (24: Too many open files)
2026/12/12 20:32:03 [alert] socket() failed (24: Too many open files) while connecting to upstream, client: 2001:db8::c9, server: naarad.metakgp.org, request: "GET /kgp-mftp/json?since=… HTTP/1.1", upstream: "http://172.19.0.6:8000/kgp-mftp/json?since=…"
2026/12/12 20:32:03 [alert] socket() failed (24: Too many open files) while connecting to upstream, client: 2001:db8::d7, server: naarad.metakgp.org, request: "GET /kgp-mftp/cdc/json?since=none HTTP/1.1", subrequest: "/auth", upstream: "http://172.19.0.5:3333/validate-jwt"
2026/12/12 20:32:03 [error] auth request unexpected status: 500 while sending to client, server: naarad.metakgp.org, request: "GET /kgp-mftp/cdc/json?since=none HTTP/1.1"
2026/12/12 20:32:06 [alert] socket() failed (24: Too many open files) while connecting to upstream, client: 2001:db8::1, server: iqps-server.metakgp.org, request: "GET /search?query=compilers&exam=midsem%2Cendsem%2Cct HTTP/1.1", upstream: "http://172.19.0.13:8080/search?…", referrer: "https://qp.metakgp.org/"
2001:db8::1 - - [12/Dec/2026:20:32:06 +0530] "GET /search?query=compilers&exam=midsem%2Cendsem%2Cct HTTP/1.1" 500 170 "https://qp.metakgp.org/" "Mozilla/5.0 …"
```]

What do we see? The request never reached IQPS; it failed in `metaploy` itself with an error `24: Too many open files`. Also, around this time other requests to the wiki and Naarad are failing. Why is `metaploy` opening so many files anyway? And what are `socket()` and `accept4()`?

= Everything is a file (descriptor)

In Unix-like systems, the way a process (a program) interacts with files is through *file descriptors*. Essentially, for any running process, its file descriptors are handles to the files it currently has open. A program can `open()` a file, which creates a new file descriptor for that program to that file. Once it has done reading/writing to it, it can `close()` it.

This is what you would expect anyway, even if you didn't know anything about Unix/Linux. But what makes this idea powerful, is that this abstraction of *file descriptors* is not just for working with files on disk. (Almost) anything that the program needs to interact with that is external to itself (like network connections) is handled by using the file abstraction. This pattern has come to be identified by the popular phrase, #link("https://en.wikipedia.org/wiki/Everything_is_a_file")[_Everything is a file_].

For two computers to communicate over the network (usually over TCP), they need to first establish a connection. For each end of this call, this network connection is represented by a *socket*, which is nothing but a file descriptor owned by the calling process. Just like a process can read from and write to normal files, the process can read from and write to this socket, which represents sending and receiving bytes over the connection. So, every such open connection that a process has, is actually an open file descriptor owned by it.

To identify the machine that we need to connect to, we use an *IP address* and a *port*. Each machine on a network is identified by an IP address, like `203.0.113.7`. But usually there can be many different things running on a machine that someone wants to connect to (a web server, an email server, etc.). So, we also add a port, which is just a number that identifies which program we want to connect to. Usually, web traffic goes to port 80 (HTTP) or port 443 (HTTPS). So, when my browser sends a request to `iqps-server.metakgp.org`, first it is resolved to the metaKGP machine's IP address (via DNS), then the browser tries to connect to the machine at port 443. `metaploy` receives this request, and forwards it to the `iqps-backend` container to handle.

`socket()` is the system call to open a new connection endpoint to somewhere; in this case `metaploy` creates a connection to the `iqps-backend` container. On the other hand, `accept4()` is the system call that a process uses to accept a connection made by someone else, i.e. someone trying to connect to this server. In our case, `metaploy` is accepting the incoming connection from the user. Both of these calls open a new file descriptor for `metaploy`. (Remember this factor of 2, this comes up many times in what follows.)

#figure(
  canvas(length: 0.9cm, {
    import cetz.draw: *
    let line-col = pick(rgb("#6e7a8c"), luma(100))
    let host-stroke = (paint: pick(rgb("#363e4d"), luma(160)), thickness: 0.9pt, dash: (4pt, 3pt))
    let fd-stroke = 0.8pt + pick(theme.accent.transparentize(35%), rgb("#15803d"))
    let fd-fill = pick(rgb("#0f1a16"), rgb("#ecfdf5"))
    let fd-fg = pick(theme.accent, rgb("#15803d"))

    // Dashed server host boundary
    rect((3.9, 0.05), (16.5, 2.85), radius: 0.16, fill: none, stroke: host-stroke)

    // Client (browser)
    content((0.5, 1.65), anchor: "east", text(size: 0.88em, fill: theme.fg)[browser])

    // metaploy container
    rect(
      (5.1, 1.0),
      (8.9, 2.3),
      radius: 0.14,
      fill: theme.surface,
      stroke: 0.9pt + pick(rgb("#4a5568"), luma(120)),
    )
    content((7.0, 1.65), text(weight: 600, font: "DejaVu Sans Mono", size: 0.86em, fill: theme.fg)[metaploy])

    // iqps-backend container
    rect(
      (12.8, 1.0),
      (16.0, 2.3),
      radius: 0.14,
      fill: theme.surface,
      stroke: 0.8pt + theme.border,
    )
    content((14.4, 1.65), text(weight: 600, font: "DejaVu Sans Mono", size: 0.86em, fill: theme.fg)[iqps-backend])

    // Socket FD badges on metaploy's left and right boundaries
    let fd-badge(x) = {
      rect((x - 0.34, 1.41), (x + 0.34, 1.89), radius: 0.09, fill: fd-fill, stroke: fd-stroke)
      content((x, 1.65), text(size: 0.68em, font: "DejaVu Sans Mono", weight: 600, fill: fd-fg)[fd])
    }
    fd-badge(5.1)
    fd-badge(8.9)

    // Incoming connection (browser <-> metaploy)
    line(
      (0.72, 1.65),
      (4.66, 1.65),
      stroke: 0.85pt + line-col,
      mark: (start: "stealth", end: "stealth", fill: line-col),
    )
    content((2.25, 2.08), text(size: 0.72em, fill: theme.muted)[incoming connection])
    content((5.1, 0.52), text(size: 0.72em, font: "DejaVu Sans Mono", fill: theme.muted)[accept4()])

    // Upstream connection (metaploy <-> iqps-backend)
    line(
      (9.34, 1.65),
      (12.7, 1.65),
      stroke: 0.85pt + line-col,
      mark: (start: "stealth", end: "stealth", fill: line-col),
    )
    content((11.02, 2.08), text(size: 0.72em, fill: theme.muted)[upstream connection])
    content((8.9, 0.52), text(size: 0.72em, font: "DejaVu Sans Mono", fill: theme.muted)[socket()])
  }),
  caption: [A single request opens at least two file descriptors in `metaploy`: one for the client and one for the upstream container],
)

#callout[
  *Docker Networks*

  So far, we were speaking of network connections between two different machines. But `metaploy` and `iqps-backend` run on the same machine. Docker puts containers on a shared virtual network, where each one gets its own address (like `172.19.0.13` for `iqps-backend`). To the programs, this looks like any other network connection, which means it still uses sockets as usual.
]

= Twenty Four

Now we are equipped to understand what the error messages mean. The specific error is this:

#nginx-log[```
2026/12/12 20:32:06 [alert] socket() failed (24: Too many open files) while connecting to upstream, client: 2001:db8::1, server: iqps-server.metakgp.org, request: "GET /search?query=compilers&exam=midsem%2Cendsem%2Cct HTTP/1.1", upstream: "http://172.19.0.13:8080/search?…", referrer: "https://qp.metakgp.org/"
```]

So what happened is that our request reached `metaploy`. Identifying it to be an IQPS request, it tried to connect to the `iqps-backend` container. However, the `socket()` call itself failed with the error `24: Too many open files`. So Nginx responded with a 500 error. Remember @500? This is the response body that Nginx returned, and the request never made it to IQPS!

When this request was made, the Nginx process had reached its limit of open file descriptors. In Linux, every process has an *FD limit* for the number of file descriptors it can own simultaneously. If this limit is reached, any attempt at opening a new file descriptor is greeted with the `24` error. By default, this limit is 1024 for a process (though, for reverse proxies like Nginx, it is recommended that a higher limit is used). So `metaploy` was reaching this limit which caused this error to happen.

By the way, Nginx was also shouting about this misconfiguration in its logs on every reload:

#nginx-log[```
2026/12/13 18:00:04 [warn] 8#8: 2048 worker_connections exceed open file resource limit: 1024
```]

Essentially, the number of connections Nginx can open was configured as 2048, but this cannot be used if the file descriptor limit is the preset default of 1024.

Let's quickly think what all this means. When our IQPS request hit `metaploy`, it was preoccupied with 1024 open file descriptors, so it didn't have any more room to create a new one, thus failing. As most network connections are short-lived, a few seconds later, some of the FDs freed up and so the site worked after refreshing a few times!

Mystery solved? Not quite. We also need to know, how often did this bottleneck occur throughout the day? By analysing the logs (and also some collected data), the following information was obtained:
- Almost 39,000 `24: Too many open files` error lines each day on average.
- Throughout the day, `metaploy` had 800 or more FDs open, and it would reach the ceiling quite a lot of times throughout the day. The numbers at night were relatively low.

#figure(
  image("media/metakgp/fds-vs-errno24.svg"),
  caption: [Open file descriptors in `metaploy` (top) and `errno 24` errors per 5-minute window (bottom, log scale) over 3.5 days (Before the fix)],
)

This is clearly not an occasional load. How are there more than 500 simultaneous connections (1024 open file descriptors) to the server in the first place? That too in the middle of winter break?

= Hiding in plain sight

Here's the first part of the answer to the question: #link("https://naarad.metakgp.org/")[*Naarad*]! While it is indeed the middle of the winter break, it is also the middle of the placement season. Also, most of the requests to Naarad are not short-lived HTTP requests!

- Naarad sends real-time push notifications to subscribed users for various notices.
- Users can use it via the website, or a mobile app. In either case, the client opens a long-lived connection with the server (either via #link("https://developer.mozilla.org/en-US/docs/Web/API/WebSockets_API")[WebSockets], or HTTP streams / #link("https://developer.mozilla.org/en-US/docs/Web/API/Server-sent_events")[Server-Sent Events]). Unlike normal HTTP requests which stay live for a short period of time, these are persistent connections, which is exactly what is needed for a real-time notification service.
- Again, each such connection will eat up 2 file descriptors for `metaploy`, for the entire duration the connection is live!
- On average, during the daytime, around 400 persistent connections exist. This itself takes up the baseline of 800 file descriptors of `metaploy`.

That leaves around 200 sockets free. That's actually quite a lot: To reach the limit, the server would need 100 people trying to connect to it simultaneously (other than the existing Naarad traffic). But from our data, it seems this is happening quite often? How? And what are those 100 people trying to connect to?

We don't have to guess, we have the data!

#figure(
  image("media/metakgp/fd-breakdown-24h.svg"),
  caption: [Breakdown of open file descriptors in `metaploy` across a 24-hour window (Dec 11, IST); other than Naarad, the Wiki holds the top share for number of open connections.],
)

(Seems like some 'people' really love visiting the wiki quite a lot!)

= The elephant in the room

#quote(block: true, attribution: [Cloudflare Blog, #link("https://blog.cloudflare.com/agentic-web/")[link]])[
  Over the past year, daily requests from AI agents on our network grew by more than 1,700%. This year, for the first time, *more than half of Internet traffic wasn't human*.
]

The new era of the Internet is characterised by one thing: *AI*. And AI _loves_ to consume a lot of data. Where does this data come from to feed the all-powerful AI? Of course, the world wide web! Bots crawl through every nook and cranny of the internet, harvesting the precious training data. And precious it is, more so day by day!

It turns out, open knowledge bases, like wikis, are actually goldmines for finding valuable data: where else would you find so much dense, structured and human written text, that too a lot of it! Crawlers are overwhelming volunteer-run servers everywhere by bombarding them with requests.

#quote(block: true, attribution: [Wikimedia Foundation, #link("https://diff.wikimedia.org/2025/04/01/how-crawlers-impact-the-operations-of-the-wikimedia-projects/")[blog]])[
  With the rise of AI, the dynamic is changing: We are observing a significant increase in request volume, with most of this traffic being driven by scraping bots collecting training data for large language models (LLMs) and other use cases. [...] When we took a closer look, we found out that at least 65% of this resource-consuming traffic we get for the website is coming from bots, a disproportionate amount given the overall pageviews from bots are about 35% of the total.
]

And a very apt quote which describes pretty similar activity as on our servers is the following:

#quote(block: true, attribution: [Drew DeVault, #link("https://drewdevault.com/blog/Stop-externalizing-your-costs-on-me/")[blog]])[
  If you think these crawlers respect `robots.txt` then you are several assumptions of good faith removed from reality. These bots crawl everything they can find, `robots.txt` be damned, including expensive endpoints like `git blame`, every page of every git log, and every commit in every repo, and they do so using random User-Agents that overlap with end-users and come from tens of thousands of IP addresses -- mostly residential, in unrelated subnets, each one making no more than one HTTP request over any time period we tried to measure...
]

MediaWiki is a complex application. There are many dynamic pages that exist on a wiki, which cannot be cached, and therefore are very expensive to create. These crawlers request these expensive pages which forces PHP to compute the page dynamically, and due to the combinatorial explosion of these dynamic pages, we have a bunch of long connections held open in `metaploy` while waiting on the wiki (many of them eventually timing out with a `504` error).

Here is an excerpt of `metaploy` logs, showing such requests to the wiki.

#nginx-log[```
203.0.113.88 - - [10/Dec/2026:19:52:03 +0530] "GET /index.php?from=20261022054925&hidebots=0&target=MA41003%3A_Linear_Algebra&title=Special%3ARecentChangesLinked HTTP/1.1" 504 562 "-" "Mozilla/5.0 …"
192.0.2.41 - - [10/Dec/2026:19:52:22 +0530] "GET /index.php?diff=prev&diffonly=1&mobileaction=toggle_view_mobile&oldid=29126 HTTP/1.1" 504 562 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) … Chrome/154.0.0.0 …"
198.51.100.19 - - [10/Dec/2026:19:52:24 +0530] "GET /index.php?action=edit&mfnoscript=1&mobileaction=toggle_view_desktop&oldid=48748 HTTP/1.1" 504 562 "-" "Mozilla/5.0 …"
2001:db8::4e - - [10/Dec/2026:22:18:03 +0530] "GET /api.php?action=feedcontributions&user=…&feedformat=atom HTTP/1.1" 200 23393 "-" "… (compatible; meta-externalagent/1.1)"
```]

- In a window of \~3.5 days for which data was analysed, around 68% of all requests to the server were pointed at the wiki, which makes 741k requests.
- Out of these requests, 78% are to dynamic pages with fields like `oldid`, `diff`, `direction`, etc.
- Rate limiting by IP doesn't work, as these dynamic requests came from 355k+ *unique* IP addresses (!). Almost all of these IP addresses (97%) made 5 or fewer requests to the wiki in this window.
- 92% of the requests themselves used spoofed Chrome/Firefox User-Agents, and the IP ranges are from a residential proxy mesh, as well as Alibaba and Tencent Cloud ranges.
- 8% of the requests were from Meta AI's crawlers (self-declared by User-Agent).
- 437 of the requests were from Googlebot.

= The full answer

So, that answers almost everything. Here's the whole chain:

- There was a 1024 FD limit on `metaploy`'s Nginx worker. 
- Persistent Naarad connections took up around 800 of them during the daytime. 
- The server is bombarded with AI crawlers visiting the Wiki. The wiki is slow, and the crawlers love uncacheable dynamic pages on it. Waves of requests clog the server's compute, and most of these timeout after 60 seconds, each holding two open sockets for the entire time.
- When such a wave pushed the total FDs used to the limit (1024), every new `socket()` and `accept4()` failed with error 24, thus causing the intermittent failures across all metaKGP services.
- A few seconds later, some of the old requests finished or timed out, freeing some of the descriptors, and thus the next refresh worked.

= The fix

The immediate fix is obviously to increase the `metaploy` limits. These are the changes (#link("https://github.com/metakgp/metaploy/pull/5")[metakgp/metaploy\#5]):

```yaml
# docker-compose.yml
ulimits:            # add fd limits
  nofile: 
    soft: 32768
    hard: 32768
```

```conf
# nginx.conf
worker_rlimit_nofile 32768;                 # 1024 by default
worker_shutdown_timeout 60s;                # don't let old workers linger on reload
events { worker_connections 8192; }         # was 2048
error_log /var/log/nginx/error.log warn;    # was debug
```

We have the following data after deploying this fix:

#figure(
  image("media/metakgp/before-after-fds-errno24.svg"),
  caption: [Open file descriptors in `metaploy` (top) and `errno 24` errors per 5-minute window (bottom, log scale) before and after raising the limit to `32768`],
)

That looks pretty good, we have completely eliminated the error `24: Too many open files`! After deploying the fix, `metaploy` sailed past the old `1024` wall (peaking at over `1800` FDs), Naarad could hold \~50 more concurrent connections that were previously getting bumped off, and IQPS went from \~3.1% Nginx `500` errors down to *zero*. Time for a happy ending?

= The rogue elephants

Well, mostly. Raising `metaploy`'s file descriptor ceiling completely solved the intermittent failures across IQPS and our other services, so a crawler burst on the wiki can no longer starve the shared reverse proxy and take everything else down with it.

However, raising a proxy limit doesn't make the AI crawlers go away. As it turns out, `metaploy`'s old `1024` ceiling had actually been acting as a crude limiter, dropping excess bot requests before they reached the wiki. With that wall gone, every crawler wave passes straight through to the wiki container, where the bottleneck simply moved downstream. Under big bursts, the wiki starts dropping connections (`502 Bad Gateway`), or times out (`504 Gateway Timeout`) requests.

#figure(
  image("media/metakgp/before-after-bottleneck-shift.svg"),
  caption: [After raising `metaploy`'s FD limit, `502`/`504` errors (top, log scale) and 1-vCPU host load (bottom) remain as crawler waves hit downstream limits],
)

Stopping distributed AI scrapers cleanly, without blocking real readers, is a much harder problem, and one that MediaWiki admins everywhere are dealing with (there is even a dedicated MediaWiki page for it: #link("https://www.mediawiki.org/wiki/BADBOT")[BADBOT]). I am not exactly sure how this should be solved, perhaps we should look at putting something like #link("https://anubis.techaro.lol/")[Anubis] in front of the wiki: a reverse proxy that distinguishes real browsers from scrapers, blocking them. If anyone has any ideas to help, hop on over to the #link("https://slack.metakgp.org")[metaKGP Slack] and let us know!

= At the end, after all

What started as just a recurring request failure from IQPS led us to explore many different ideas like Docker, Nginx, file descriptors in Linux, and even web crawlers. All of this to investigate and fix the famed `24: Too many open files` error, which involved changing a default limit of 1024.

If you found any of this interesting, you are encouraged to drop a message in our #link("https://slack.metakgp.org")[Slack], check out any of our #link("https://metakgp.org/#/projects")[projects] and help us keep them running, or even propose and build something else you find cool! (You can also just join in and say hi, that will be appreciated too :3)

Hopefully, the next time you're scrambling for papers the night before endsems, you won't be greeted with _"Error fetching data. Please try again later."_