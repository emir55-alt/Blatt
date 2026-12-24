#set document(title: "Algorithms, Gently", author: "Blatt examples")
#set page(width: 17cm, height: 24cm, margin: (x: 2.2cm, top: 2.4cm, bottom: 2.2cm))
#set text(font: "Libertinus Serif", size: 11pt, lang: "en")
#set par(justify: true, leading: 0.72em, spacing: 1.05em)
#show raw.where(block: true): b => block(fill: luma(244), inset: 11pt, radius: 4pt, width: 100%, text(size: 9.2pt, b))
#show heading.where(level: 1): h => { pagebreak(); v(2.2cm); text(size: 25pt, weight: "bold", h.body); v(0.9cm) }
#show heading.where(level: 2): set block(sticky: true)
#show heading.where(level: 2): h => block(sticky: true, { v(0.5em); text(size: 14pt, weight: "bold", h.body); v(0.35em) })

#page(margin: 0pt, fill: rgb("#101216"))[
  #place(top + left, dx: 2cm, dy: 2.6cm, text(fill: white, size: 50pt, weight: "bold")[Algorithms,\ Gently])
  #place(bottom + left, dx: 2cm, dy: -2cm, text(fill: luma(170), size: 13pt)[Six short chapters. No shouting.])
  #for i in range(9) { place(top + left, dx: 2cm + i * 1.45cm, dy: 18.4cm - calc.pow(i, 2) * 0.115cm, rect(width: 0.95cm, height: 1.4cm + calc.pow(i, 2) * 0.115cm, radius: 2pt, fill: if i == 6 { rgb("#ffd21f") } else { white })) }
]
#counter(page).update(1)
#set page(numbering: "1")

= Counting Steps
A program that is fast on your laptop may still be slow. What we want to know is how the work grows when the input grows. If a list doubles in length and the program takes twice as long, that is honest work. If it takes four times as long, somebody wrote a loop inside a loop.

We write this growth with a capital O. Constants fall away, because a faster computer would change them anyway.

$ 3 n^2 + 10 n + 7 = O(n^2) $

== What counts as a step
A comparison, an assignment, an addition. Anything that takes the same time no matter how large the input is. Looking up `a[i]` is one step. Searching for a value in `a` is not, even if your language lets you write it in one line.

== The usual suspects
#table(columns: (1fr, 1fr, 1.6fr), stroke: none, inset: (x: 0pt, y: 6pt),
  table.hline(stroke: 0.8pt), [*Growth*], [*Name*], [*Where you meet it*], table.hline(stroke: 0.4pt),
  $O(1)$, [constant], [hash table lookup], $O(log n)$, [logarithmic], [binary search], $O(n)$, [linear], [reading a file once],
  $O(n log n)$, [linearithmic], [a good sort], $O(n^2)$, [quadratic], [a hopeful sort], table.hline(stroke: 0.8pt))

= Searching
Think of a dictionary, the paper kind. Nobody reads it from the first page to find a word. You open it in the middle, decide which half the word must be in, and throw the other half away. Do that again and again, and the word has nowhere left to hide.

== Binary search
The list must be sorted. Every round halves what is left, so a million entries need about twenty looks. That is the whole trick, and it is one of the best bargains in computing.

```python
def binary_search(items, target):
    low, high = 0, len(items) - 1
    while low <= high:
        middle = (low + high) // 2
        if items[middle] == target:
            return middle
        if items[middle] < target:
            low = middle + 1
        else:
            high = middle - 1
    return None
```

The two lines with `+ 1` and `- 1` matter. Leave them out and the loop can run forever on a list with two entries. Almost everyone writes this bug once.

== When not to bother
For ten entries, a plain loop is faster to write, faster to read and just as fast to run. Sorting a list only to search it once costs more than it saves.

== How many looks?
After $k$ rounds, $n / 2^k$ entries are left. The search ends when one entry remains:

$ n / 2^k = 1 quad ==> quad k = log_2 n $

#align(center, block(inset: 10pt, grid(columns: (auto, 8cm), column-gutter: 10pt, row-gutter: 9pt, align: (right + horizon, left + horizon),
  ..for (r, w) in (16, 8, 4, 2, 1).enumerate() { (text(size: 9pt)[round #r], rect(width: w * 0.5cm, height: 0.42cm, radius: 2pt, fill: if w == 1 { rgb("#ffd21f") } else { luma(200) })) })))

Sixteen entries, four rounds. Thirty-two entries, five. Doubling the list costs a single extra look.

= Sorting
Sorting is the task every course starts with, because everybody has sorted a hand of cards and nobody has thought about how.

== Insertion sort
Take the next card, slide it left until it fits. It is quadratic, but on short or nearly sorted lists it beats cleverer methods, which is why the clever methods use it for their last few entries.

```python
def insertion_sort(items):
    for i in range(1, len(items)):
        current = items[i]
        j = i - 1
        while j >= 0 and items[j] > current:
            items[j + 1] = items[j]
            j -= 1
        items[j + 1] = current
```

== Merge sort
Split the list in half, sort both halves, then merge them by always taking the smaller front card. The splitting is $log n$ levels deep and each level touches every entry once.

$ T(n) = 2 T(n / 2) + n = O(n log n) $

= Trees
A tree is a list that learned to branch. Each node has a value and children, and there is exactly one path from the root to any node.

== Walking a tree
There are two sensible orders. Go deep first and you need a stack. Go wide first and you need a queue. Recursion hands you the stack for free.

```python
def depth(node):
    if node is None:
        return 0
    return 1 + max(depth(node.left), depth(node.right))
```

== Keeping it balanced
Insert sorted values into a plain search tree and you get a linked list with extra steps. Balanced trees rotate a few nodes after each insert so that no branch grows much longer than the others.

= Graphs
Cities and roads, people and friendships, pages and links. Whenever things are connected, there is a graph, and most questions about it are some form of "how do I get from here to there".

== Breadth first
Visit all neighbours, then all their neighbours. The first time you reach a node, you have found a shortest path to it, as long as every edge costs the same.

```python
from collections import deque

def distances(graph, start):
    found = {start: 0}
    queue = deque([start])
    while queue:
        node = queue.popleft()
        for neighbour in graph[node]:
            if neighbour not in found:
                found[neighbour] = found[node] + 1
                queue.append(neighbour)
    return found
```

== When roads have lengths
If edges have costs, replace the queue with a priority queue. That is Dijkstra's algorithm, and it is the reason your phone knows the way home.

= Knowing When to Stop
Some problems have no fast exact answer that anyone knows of. Packing a suitcase perfectly is one of them. Packing it well enough takes two minutes.

== Good enough
A greedy method takes the best looking option at every step and never looks back. Sometimes that is provably optimal, often it is merely fine, and fine ships.

== A last word
Measure before you optimise. Then measure again, because the slow part is rarely where you thought it was.
