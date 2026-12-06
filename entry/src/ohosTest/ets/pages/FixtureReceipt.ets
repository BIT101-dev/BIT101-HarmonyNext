@Entry
@Component
struct FixtureReceipt {
  @StorageProp('fixtureReceivedUri') uri: string = '';
  build() { Text(this.uri).id('fixture-received-uri') }
}
