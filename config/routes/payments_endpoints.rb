scope module: 'payments' do
  namespace :admin do
    resources :payouts, only: %i[index show], constraints: { id: /[0-9A-Za-z_-]+/ }
  end
end
